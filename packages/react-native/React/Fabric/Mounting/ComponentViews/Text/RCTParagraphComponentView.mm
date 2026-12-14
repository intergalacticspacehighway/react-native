/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#import "RCTParagraphComponentView.h"

#import <unordered_set>
#import "RCTParagraphComponentAccessibilityProvider.h"

#import <MobileCoreServices/UTCoreTypes.h>
#import <react/featureflags/ReactNativeFeatureFlags.h>
#import <react/renderer/components/text/ParagraphComponentDescriptor.h>
#import <react/renderer/components/text/ParagraphProps.h>
#import <react/renderer/components/text/ParagraphState.h>
#import <react/renderer/components/text/RawTextComponentDescriptor.h>
#import <react/renderer/components/text/TextComponentDescriptor.h>
#import <react/renderer/textlayoutmanager/RCTAttributedTextUtils.h>
#import <react/renderer/textlayoutmanager/RCTTextLayoutManager.h>
#import <react/renderer/textlayoutmanager/TextLayoutManager.h>
#import <react/utils/ManagedObjectWrapper.h>

#import "RCTConversions.h"
#import <React/RCTAssert.h>
#import <cxxreact/TraceSection.h>
#import <react/renderer/mounting/ShadowViewMutation.h>
#import <atomic>
#import <cstring>
#import <mutex>
#import <optional>
#import <unordered_map>
#import <vector>
#import "RCTFabricComponentsPlugins.h"

using namespace facebook::react;

@interface RCTTextLayoutManager (RCTParagraphComponentViewPrivate)

- (CGRect)drawingFrameForAttributedString:(const facebook::react::AttributedString &)attributedString
                      paragraphAttributes:(facebook::react::ParagraphAttributes)paragraphAttributes
                                    frame:(CGRect)frame
                           containerFrame:(CGRect *)containerFrame;

@end

static BOOL RCTAttributedStringHasAttachments(const AttributedString &attributedString)
{
  for (const auto &fragment : attributedString.getFragments()) {
    if (fragment.isAttachment()) {
      return YES;
    }
  }
  return NO;
}

// ParagraphTextView is an auxiliary view we set as contentView so the drawing
// can happen on top of the layers manipulated by RCTViewComponentView (the parent view)
@interface RCTParagraphTextView : UIView

@property (nonatomic) ParagraphShadowNode::ConcreteState::Shared state;
@property (nonatomic) ParagraphAttributes paragraphAttributes;
@property (nonatomic) LayoutMetrics layoutMetrics;
@property (nonatomic) CGRect drawingFrame;

@end

#if !TARGET_OS_TV
@interface RCTParagraphComponentView () <UIEditMenuInteractionDelegate>

@property (nonatomic, nullable) UIEditMenuInteraction *editMenuInteraction API_AVAILABLE(ios(16.0));

@end
#else
@interface RCTParagraphComponentView ()
@end
#endif

@implementation RCTParagraphComponentView {
  ParagraphAttributes _paragraphAttributes;
  RCTParagraphComponentAccessibilityProvider *_accessibilityProvider;
  UILongPressGestureRecognizer *_longPressGestureRecognizer;
  RCTParagraphTextView *_textView;
  CGRect _textLayoutFrame;
}

- (instancetype)initWithFrame:(CGRect)frame
{
  if (self = [super initWithFrame:frame]) {
    _props = ParagraphShadowNode::defaultSharedProps();

    self.opaque = NO;
    _textView = [RCTParagraphTextView new];
    _textView.backgroundColor = UIColor.clearColor;
    _textView.drawingFrame = self.bounds;
    self.contentView = _textView;
  }

  return self;
}

- (NSString *)description
{
  NSString *superDescription = [super description];

  // Cutting the last `>` character.
  if (superDescription.length > 0 && [superDescription characterAtIndex:superDescription.length - 1] == '>') {
    superDescription = [superDescription substringToIndex:superDescription.length - 1];
  }

  return [NSString stringWithFormat:@"%@; attributedText = %@>", superDescription, self.attributedText];
}

- (NSAttributedString *_Nullable)attributedText
{
  if (!_textView.state) {
    return nil;
  }

  return RCTNSAttributedStringFromAttributedString(_textView.state->getData().attributedString);
}

#pragma mark - RCTComponentViewProtocol

+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<ParagraphComponentDescriptor>();
}

+ (std::vector<facebook::react::ComponentDescriptorProvider>)supplementalComponentDescriptorProviders
{
  return {
      concreteComponentDescriptorProvider<RawTextComponentDescriptor>(),
      concreteComponentDescriptorProvider<TextComponentDescriptor>()};
}

- (void)updateProps:(const Props::Shared &)props oldProps:(const Props::Shared &)oldProps
{
  const auto &oldParagraphProps = static_cast<const ParagraphProps &>(*_props);
  const auto &newParagraphProps = static_cast<const ParagraphProps &>(*props);

  _paragraphAttributes = newParagraphProps.paragraphAttributes;
  _textView.paragraphAttributes = _paragraphAttributes;

  if (newParagraphProps.isSelectable != oldParagraphProps.isSelectable) {
    if (newParagraphProps.isSelectable) {
      [self enableContextMenu];
    } else {
      [self disableContextMenu];
    }
  }

  [super updateProps:props oldProps:oldProps];
}

- (void)updateState:(const State::Shared &)state oldState:(const State::Shared &)oldState
{
  auto newState = std::static_pointer_cast<const ParagraphShadowNode::ConcreteState>(state);
  // A relayout yields a new state even for unchanged text (the attributed
  // string records fragment layout metrics); redraw only when content or
  // paragraph attributes changed. Attachments are sized from those metrics.
  BOOL needsDisplay = YES;
  if (newState && _textView.state) {
    const auto &newData = newState->getData();
    // Compare with the state the view last drew, which recycling can make differ from `oldState`.
    const auto &oldData = _textView.state->getData();
    needsDisplay = !newData.attributedString.isContentEqual(oldData.attributedString) ||
        newData.paragraphAttributes != oldData.paragraphAttributes ||
        RCTAttributedStringHasAttachments(newData.attributedString);
  }
  _textView.state = newState;
  if (needsDisplay) {
    [_textView setNeedsDisplay];
  }

  // If the attributed string has changed, we need to notify the accessibility system that something changed,
  // otherwise it may hold on to stale values (this happens most often when an element is updated async)
  // https://github.com/react/react-native/issues/58145
  if (state && oldState) {
    const auto &newData = std::static_pointer_cast<const ParagraphShadowNode::ConcreteState>(state)->getData();
    const auto &oldData = std::static_pointer_cast<const ParagraphShadowNode::ConcreteState>(oldState)->getData();
    if (!newData.attributedString.isContentEqual(oldData.attributedString)) {
      // Changes inside a hidden subtree must not interrupt VoiceOver on visible content.
      UIView *view = self;
      while (view != nil) {
        if (view.accessibilityElementsHidden) {
          return;
        }
        view = view.superview;
      }
      UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
    }
  }
}

- (void)updateLayoutMetrics:(const LayoutMetrics &)layoutMetrics
           oldLayoutMetrics:(const LayoutMetrics &)oldLayoutMetrics
{
  // Drawing depends on size, content frame and scale, not on position.
  BOOL needsDisplay = _layoutMetrics.frame.size != layoutMetrics.frame.size ||
      _layoutMetrics.getContentFrame() != layoutMetrics.getContentFrame() ||
      _layoutMetrics.pointScaleFactor != layoutMetrics.pointScaleFactor;

  // Using stored `_layoutMetrics` as `oldLayoutMetrics` here to avoid
  // re-applying individual sub-values which weren't changed.
  [super updateLayoutMetrics:layoutMetrics oldLayoutMetrics:_layoutMetrics];
  _textView.layoutMetrics = _layoutMetrics;
  if (needsDisplay) {
    [_textView setNeedsDisplay];
  }
}

- (void)finalizeUpdates:(RNComponentViewUpdateMask)updateMask
{
  [super finalizeUpdates:updateMask];
  if ((updateMask & (RNComponentViewUpdateMaskState | RNComponentViewUpdateMaskLayoutMetrics)) != 0) {
    [self _updateTextViewFrame];
  }
}

- (void)prepareForRecycle
{
  [super prepareForRecycle];
  _textView.state = nullptr;
  _accessibilityProvider = nil;
}

- (void)_updateTextViewFrame
{
  CGRect textViewFrame = self.bounds;
  CGRect drawingFrame = RCTCGRectFromRect(_layoutMetrics.getContentFrame());

  // Lay out the text in the size the paragraph has in the shadow tree rather than in the current frame, which
  // LayoutAnimation interpolates. Otherwise, line breaks change on every frame and words jump between lines.
  // The text view clips the text to the current bounds.
  if (_textView.state) {
    drawingFrame.size = RCTCGSizeFromSize(_textView.state->getData().layoutSize);
  }

  if (ReactNativeFeatureFlags::enableIOSCompressedTextFrameAdjustment() && _textView.state &&
      drawingFrame.size.height > 0) {
    const auto &stateData = _textView.state->getData();
    auto textLayoutManager = stateData.layoutManager.lock();
    if (textLayoutManager) {
      RCTTextLayoutManager *nativeTextLayoutManager =
          (RCTTextLayoutManager *)unwrapManagedObject(textLayoutManager->getNativeTextLayoutManager());
      CGRect drawingContainerFrame = drawingFrame;
      drawingFrame = [nativeTextLayoutManager drawingFrameForAttributedString:stateData.attributedString
                                                          paragraphAttributes:_paragraphAttributes
                                                                        frame:drawingFrame
                                                               containerFrame:&drawingContainerFrame];
      textViewFrame = CGRectUnion(textViewFrame, drawingContainerFrame);
    }
  }

  _textLayoutFrame = drawingFrame;
  _textView.frame = textViewFrame;
  _textView.drawingFrame = CGRectOffset(drawingFrame, -textViewFrame.origin.x, -textViewFrame.origin.y);
}

#pragma mark - Accessibility

- (NSString *)accessibilityLabel
{
  NSString *label = super.accessibilityLabel;
  if ([label length] > 0) {
    return label;
  }
  return self.attributedText.string;
}

- (NSString *)accessibilityLabelForCoopting
{
  return self.accessibilityLabel;
}

- (BOOL)isAccessibilityElement
{
  // All accessibility functionality of the component is implemented in `accessibilityElements` method below.
  // Hence to avoid calling all other methods from `UIAccessibilityContainer` protocol (most of them have default
  // implementations), we return here `NO`.
  return NO;
}

- (NSArray *)accessibilityElements
{
  const auto &paragraphProps = static_cast<const ParagraphProps &>(*_props);

  // If the component is not `accessible`, we return an empty array.
  // We do this because logically all nested <Text> components represent the content of the <Paragraph> component;
  // in other words, all nested <Text> components individually have no sense without the <Paragraph>.
  if (!_textView.state || !paragraphProps.accessible) {
    return [NSArray new];
  }

  auto &data = _textView.state->getData();

  if (![_accessibilityProvider isUpToDate:data.attributedString]) {
    auto textLayoutManager = data.layoutManager.lock();
    if (textLayoutManager) {
      RCTTextLayoutManager *nativeTextLayoutManager =
          (RCTTextLayoutManager *)unwrapManagedObject(textLayoutManager->getNativeTextLayoutManager());
      CGRect frame = _textLayoutFrame;
      _accessibilityProvider =
          [[RCTParagraphComponentAccessibilityProvider alloc] initWithString:data.attributedString
                                                               layoutManager:nativeTextLayoutManager
                                                         paragraphAttributes:data.paragraphAttributes
                                                                       frame:frame
                                                                        view:self];
    }
  }

  NSArray<UIAccessibilityElement *> *elements = _accessibilityProvider.accessibilityElements;
  if ([elements count] > 0) {
    elements[0].isAccessibilityElement =
        elements[0].accessibilityTraits & UIAccessibilityTraitLink || ![self isAccessibilityCoopted];
  }
  return elements;
}

- (BOOL)isAccessibilityCoopted
{
  UIView *ancestor = self.superview;
  NSMutableSet<UIView *> *cooptingCandidates = [NSMutableSet new];
  while (ancestor) {
    if ([ancestor isKindOfClass:[RCTViewComponentView class]]) {
      if ([((RCTViewComponentView *)ancestor) accessibilityLabelForCoopting]) {
        // We found a label above us. That would be coopted before we would be
        return NO;
      } else if ([((RCTViewComponentView *)ancestor) wantsToCooptLabel]) {
        // We found an view that is looking to coopt a label below it
        [cooptingCandidates addObject:ancestor];
      }

      NSArray *elements = ancestor.accessibilityElements;
      if ([elements count] > 0 && [cooptingCandidates count] > 0) {
        for (NSObject *element in elements) {
          if ([element isKindOfClass:[UIView class]] && [cooptingCandidates containsObject:((UIView *)element)]) {
            return YES;
          }
        }
      }
    } else if (![ancestor isKindOfClass:[RCTViewComponentView class]] && ancestor.accessibilityLabel) {
      // Same as above, for UIView case. Cannot call this on RCTViewComponentView
      // as it is recursive and quite expensive.
      return NO;
    }
    ancestor = ancestor.superview;
  }

  return NO;
}

- (UIAccessibilityTraits)accessibilityTraits
{
  return [super accessibilityTraits] | UIAccessibilityTraitStaticText;
}

#pragma mark - RCTTouchableComponentViewProtocol

- (SharedTouchEventEmitter)touchEventEmitterAtPoint:(CGPoint)point
{
  const auto &state = _textView.state;
  if (!state) {
    return _eventEmitter;
  }

  const auto &stateData = state->getData();
  auto textLayoutManager = stateData.layoutManager.lock();

  if (!textLayoutManager) {
    return _eventEmitter;
  }

  RCTTextLayoutManager *nativeTextLayoutManager =
      (RCTTextLayoutManager *)unwrapManagedObject(textLayoutManager->getNativeTextLayoutManager());
  CGRect frame = _textLayoutFrame;

  auto eventEmitter = [nativeTextLayoutManager getEventEmitterWithAttributeString:stateData.attributedString
                                                              paragraphAttributes:_paragraphAttributes
                                                                            frame:frame
                                                                          atPoint:point];

  if (!eventEmitter) {
    return _eventEmitter;
  }

  assert(std::dynamic_pointer_cast<const TouchEventEmitter>(eventEmitter));
  return std::static_pointer_cast<const TouchEventEmitter>(eventEmitter);
}

#pragma mark - Context Menu

#if !TARGET_OS_TV
- (void)enableContextMenu
{
  _longPressGestureRecognizer = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                              action:@selector(handleLongPress:)];

  if (@available(iOS 16.0, *)) {
    _editMenuInteraction = [[UIEditMenuInteraction alloc] initWithDelegate:self];
    [self addInteraction:_editMenuInteraction];
  }
  [self addGestureRecognizer:_longPressGestureRecognizer];
}

- (void)disableContextMenu
{
  [self removeGestureRecognizer:_longPressGestureRecognizer];
  if (@available(iOS 16.0, *)) {
    [self removeInteraction:_editMenuInteraction];
    _editMenuInteraction = nil;
  }
  _longPressGestureRecognizer = nil;
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture
{
  if (@available(iOS 16.0, macCatalyst 16.0, *)) {
    CGPoint location = [gesture locationInView:self];
    UIEditMenuConfiguration *config = [UIEditMenuConfiguration configurationWithIdentifier:nil sourcePoint:location];
    if (_editMenuInteraction) {
      [_editMenuInteraction presentEditMenuWithConfiguration:config];
    }
  } else {
    UIMenuController *menuController = [UIMenuController sharedMenuController];

    if (menuController.isMenuVisible) {
      return;
    }

    [menuController showMenuFromView:self rect:self.bounds];
  }
}

- (BOOL)canBecomeFirstResponder
{
  const auto &paragraphProps = static_cast<const ParagraphProps &>(*_props);
  return paragraphProps.isSelectable;
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender
{
  const auto &paragraphProps = static_cast<const ParagraphProps &>(*_props);

  if (paragraphProps.isSelectable && action == @selector(copy:)) {
    return YES;
  }

  return [self.nextResponder canPerformAction:action withSender:sender];
}

- (void)copy:(id)sender
{
  NSAttributedString *attributedText = self.attributedText;

  NSMutableDictionary *item = [NSMutableDictionary new];

  NSData *rtf = [attributedText dataFromRange:NSMakeRange(0, attributedText.length)
                           documentAttributes:@{NSDocumentTypeDocumentAttribute : NSRTFDTextDocumentType}
                                        error:nil];

  if (rtf) {
    [item setObject:rtf forKey:(id)kUTTypeFlatRTFD];
  }

  [item setObject:attributedText.string forKey:(id)kUTTypeUTF8PlainText];

  UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
  pasteboard.items = @[ item ];
}
#else
- (void)enableContextMenu
{
}

- (void)disableContextMenu
{
}
#endif

@end

Class<RCTComponentViewProtocol> RCTParagraphCls(void)
{
  return RCTParagraphComponentView.class;
}

// Text rendering (prototype): the text is drawn into an image, outside of `drawRect:`.
// Views that need display during a mount transaction are collected, and at the end of the
// transaction `RCTParagraphPrerenderPendingTextViews` draws all of them in parallel on all cores.
// In the Core Animation commit that follows, `displayLayer:` only sets the prepared image.
// A view without a matching prepared image draws synchronously, as before.

static BOOL RCTParallelTextRenderingEnabled(void)
{
  static BOOL enabled;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    const char *value = getenv("BENCH_PARALLEL_TEXT");
    enabled = value == nullptr || strcmp(value, "0") != 0;
  });
  return enabled;
}

static NSHashTable<RCTParagraphTextView *> *RCTPendingTextViews(void)
{
  static NSHashTable *table;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    table = [NSHashTable weakObjectsHashTable];
  });
  return table;
}

// Everything needed to draw, copied on the main thread so the drawing can run on any thread.
struct RCTParagraphRenderInput {
  ParagraphShadowNode::ConcreteState::Shared state;
  ParagraphAttributes paragraphAttributes;
  CGRect drawingFrame;
  CGSize size;
  CGFloat scale;

  bool operator==(const RCTParagraphRenderInput &rhs) const
  {
    return state == rhs.state && paragraphAttributes == rhs.paragraphAttributes &&
        CGRectEqualToRect(drawingFrame, rhs.drawingFrame) && CGSizeEqualToSize(size, rhs.size) && scale == rhs.scale;
  }
};

@implementation RCTParagraphTextView {
  CAShapeLayer *_highlightLayer;
  std::optional<RCTParagraphRenderInput> _preparedInput;
  UIImage *_preparedImage;
  UIBezierPath *_preparedHighlightPath;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event
{
  return nil;
}

- (void)setNeedsDisplay
{
  // UIView ignores `setNeedsDisplay` when the class does not override `drawRect:`, so mark the layer.
  [self.layer setNeedsDisplay];
  if (RCTParallelTextRenderingEnabled()) {
    [RCTPendingTextViews() addObject:self];
  }
}

- (RCTParagraphRenderInput)_renderInput
{
  return RCTParagraphRenderInput{
      .state = _state,
      .paragraphAttributes = _paragraphAttributes,
      .drawingFrame = _drawingFrame,
      .size = self.bounds.size,
      // Not `contentScaleFactor`: it stays 1 for a view that does not override `drawRect:`.
      .scale = _layoutMetrics.pointScaleFactor > 0 ? _layoutMetrics.pointScaleFactor : UIScreen.mainScreen.scale,
  };
}

// Thread-safe: uses only `input`, and TextKit objects that are created for this call.
static UIImage *RCTRenderParagraph(const RCTParagraphRenderInput &input, UIBezierPath *__autoreleasing *highlightPath)
{
  if (!input.state || input.size.width <= 0 || input.size.height <= 0) {
    return nil;
  }
  const auto &stateData = input.state->getData();
  auto textLayoutManager = stateData.layoutManager.lock();
  if (!textLayoutManager) {
    return nil;
  }
  RCTTextLayoutManager *nativeTextLayoutManager =
      (RCTTextLayoutManager *)unwrapManagedObject(textLayoutManager->getNativeTextLayoutManager());

  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = input.scale;
  format.opaque = NO;
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:input.size format:format];
  __block UIBezierPath *path = nil;
  UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    [nativeTextLayoutManager drawAttributedString:stateData.attributedString
                              paragraphAttributes:input.paragraphAttributes
                                            frame:input.drawingFrame
                                drawHighlightPath:^(UIBezierPath *highlight) {
                                  path = highlight;
                                }];
  }];
  if (highlightPath != nullptr) {
    *highlightPath = path;
  }
  return image;
}

- (void)_applyImage:(UIImage *)image highlightPath:(UIBezierPath *)highlightPath
{
  self.layer.contents = (id)image.CGImage;
  self.layer.contentsScale = image.scale;
  if (highlightPath) {
    if (!_highlightLayer) {
      _highlightLayer = [CAShapeLayer layer];
      _highlightLayer.fillColor = [UIColor colorWithWhite:0 alpha:0.25].CGColor;
      [self.layer addSublayer:_highlightLayer];
    }
    _highlightLayer.position = _drawingFrame.origin;
    _highlightLayer.path = highlightPath.CGPath;
  } else {
    [_highlightLayer removeFromSuperlayer];
    _highlightLayer = nil;
  }
}

- (void)displayLayer:(CALayer *)layer
{
  auto input = [self _renderInput];
  if (_preparedInput.has_value() && *_preparedInput == input) {
    [self _applyImage:_preparedImage highlightPath:_preparedHighlightPath];
  } else {
    UIBezierPath *highlightPath = nil;
    UIImage *image = RCTRenderParagraph(input, &highlightPath);
    [self _applyImage:image highlightPath:highlightPath];
  }
  _preparedInput.reset();
  _preparedImage = nil;
  _preparedHighlightPath = nil;
}

- (void)_setPreparedImage:(UIImage *)image
            highlightPath:(UIBezierPath *)highlightPath
                 forInput:(const RCTParagraphRenderInput &)input
{
  _preparedInput = input;
  _preparedImage = image;
  _preparedHighlightPath = highlightPath;
}

@end

// Paragraphs drawn on background threads while the main thread mounts, keyed by their state.
struct RCTEarlyParagraphRender {
  RCTParagraphRenderInput input;
  UIImage *image;
  UIBezierPath *highlightPath;
};

static std::mutex &RCTEarlyRendersMutex()
{
  static std::mutex mutex;
  return mutex;
}

static std::unordered_map<const void *, RCTEarlyParagraphRender> &RCTEarlyRenders()
{
  static std::unordered_map<const void *, RCTEarlyParagraphRender> renders;
  return renders;
}

// The paragraphs of the current transaction. Workers and the main thread take items with `next`.
struct RCTEarlyRenderBatch {
  std::vector<RCTParagraphRenderInput> inputs;
  std::atomic<size_t> next{0};

  // Draws items until none is left. Thread-safe.
  void drain()
  {
    for (size_t i = next++; i < inputs.size(); i = next++) {
      @autoreleasepool {
        const auto &input = inputs[i];
        UIBezierPath *path = nil;
        UIImage *image = RCTRenderParagraph(input, &path);
        std::lock_guard<std::mutex> lock(RCTEarlyRendersMutex());
        RCTEarlyRenders()[input.state.get()] = RCTEarlyParagraphRender{input, image, path};
      }
    }
  }
};

// Main thread only.
static std::shared_ptr<RCTEarlyRenderBatch> &RCTCurrentEarlyRenderBatch()
{
  static std::shared_ptr<RCTEarlyRenderBatch> batch;
  return batch;
}

static dispatch_group_t RCTEarlyRendersGroup()
{
  static dispatch_group_t group;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    group = dispatch_group_create();
  });
  return group;
}

// States of paragraphs that a tree prerender already queued (any thread). Cleared when the renders are collected.
static std::unordered_set<const void *> &RCTEarlyQueuedStates()
{
  static std::unordered_set<const void *> states;
  return states;
}

static void RCTAddParagraphInput(std::vector<RCTParagraphRenderInput> &inputs, const ShadowView &shadowView)
{
  auto state = std::static_pointer_cast<const ParagraphShadowNode::ConcreteState>(shadowView.state);
  const auto &props = static_cast<const ParagraphProps &>(*shadowView.props);
  const auto &layoutMetrics = shadowView.layoutMetrics;
  // Same values as `_updateTextViewFrame` and `_renderInput` will compute for the view.
  CGRect drawingFrame = RCTCGRectFromRect(layoutMetrics.getContentFrame());
  drawingFrame.size = RCTCGSizeFromSize(state->getData().layoutSize);
  inputs.push_back(RCTParagraphRenderInput{
      .state = state,
      .paragraphAttributes = props.paragraphAttributes,
      .drawingFrame = drawingFrame,
      .size = RCTCGSizeFromSize(layoutMetrics.frame.size),
      .scale = layoutMetrics.pointScaleFactor,
  });
}

static void RCTCollectParagraphs(const ShadowNode &node, std::vector<RCTParagraphRenderInput> &inputs)
{
  for (const auto &child : node.getChildren()) {
    if (std::strcmp(child->getComponentName(), "Paragraph") == 0) {
      ShadowView shadowView(*child);
      if (shadowView.state && shadowView.props) {
        RCTAddParagraphInput(inputs, shadowView);
      }
      continue; // A paragraph's children are text fragments, not views.
    }
    RCTCollectParagraphs(*child, inputs);
  }
}

void RCTParagraphPrerenderTreeAsync(const ShadowNode &root)
{
  if (!RCTParallelTextRenderingEnabled() || ReactNativeFeatureFlags::enableIOSCompressedTextFrameAdjustment()) {
    return;
  }
  auto batch = std::make_shared<RCTEarlyRenderBatch>();
  RCTCollectParagraphs(root, batch->inputs);
  if (batch->inputs.empty()) {
    return;
  }
  TraceSection s("RCTParagraphPrerenderTreeAsync", "count", (int)batch->inputs.size());
  {
    std::lock_guard<std::mutex> lock(RCTEarlyRendersMutex());
    for (const auto &input : batch->inputs) {
      RCTEarlyQueuedStates().insert(input.state.get());
    }
  }
  // The main thread is busy (app launch); use every core but one.
  NSUInteger cores = NSProcessInfo.processInfo.activeProcessorCount;
  NSUInteger workers = MIN((NSUInteger)MAX((NSInteger)cores - 1, (NSInteger)1), (NSUInteger)batch->inputs.size());
  dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
  for (NSUInteger worker = 0; worker < workers; worker++) {
    dispatch_group_async(RCTEarlyRendersGroup(), queue, ^{
      batch->drain();
    });
  }
}

void RCTParagraphPrerenderMutationsAsync(const ShadowViewMutationList &mutations)
{
  RCTAssertMainQueue();
  if (!RCTParallelTextRenderingEnabled() || ReactNativeFeatureFlags::enableIOSCompressedTextFrameAdjustment()) {
    // With the compressed text frame adjustment, the drawing frame depends on more than the mutation.
    return;
  }
  // The last shadow view of each paragraph in this transaction is the one that will be displayed.
  std::unordered_map<Tag, const ShadowView *> paragraphs;
  for (const auto &mutation : mutations) {
    if (mutation.type != ShadowViewMutation::Create && mutation.type != ShadowViewMutation::Insert &&
        mutation.type != ShadowViewMutation::Update) {
      continue;
    }
    const auto &shadowView = mutation.newChildShadowView;
    if (shadowView.state && shadowView.props && std::strcmp(shadowView.componentName, "Paragraph") == 0) {
      paragraphs[shadowView.tag] = &shadowView;
    }
  }
  {
    // Skip what a tree prerender already queued.
    std::lock_guard<std::mutex> lock(RCTEarlyRendersMutex());
    if (!RCTEarlyQueuedStates().empty()) {
      for (auto it = paragraphs.begin(); it != paragraphs.end();) {
        it = RCTEarlyQueuedStates().count(it->second->state.get()) ? paragraphs.erase(it) : std::next(it);
      }
    }
  }
  if (paragraphs.empty()) {
    return;
  }
  TraceSection s("RCTParagraphPrerenderMutationsAsync", "count", (int)paragraphs.size());
  auto batch = std::make_shared<RCTEarlyRenderBatch>();
  batch->inputs.reserve(paragraphs.size());
  for (const auto &entry : paragraphs) {
    RCTAddParagraphInput(batch->inputs, *entry.second);
  }
  RCTCurrentEarlyRenderBatch() = batch;

  // A few workers, below the main thread's priority: the main thread mounts at the same time and must keep
  // a performance core. (At the main thread's priority, the workers took every core and stalled the mount.)
  // After the mount, the main thread draws what is left (see `RCTParagraphPrerenderPendingTextViews`).
  NSUInteger cores = NSProcessInfo.processInfo.activeProcessorCount;
  NSUInteger workers = MIN((NSUInteger)MAX((NSInteger)cores - 2, (NSInteger)1), (NSUInteger)batch->inputs.size());
  dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
  for (NSUInteger worker = 0; worker < workers; worker++) {
    dispatch_group_async(RCTEarlyRendersGroup(), queue, ^{
      batch->drain();
    });
  }
}

void RCTParagraphPrerenderPendingTextViews(void)
{
  RCTAssertMainQueue();
  // Collect what the background threads drew during the mount.
  std::unordered_map<const void *, RCTEarlyParagraphRender> earlyRenders;
  {
    TraceSection s("RCTParagraphPrerenderPendingTextViews::waitForEarlyRenders");
    // Help with what the workers have not started, then wait for what they are drawing.
    if (auto batch = std::move(RCTCurrentEarlyRenderBatch())) {
      batch->drain();
    }
    dispatch_group_wait(RCTEarlyRendersGroup(), DISPATCH_TIME_FOREVER);
    std::lock_guard<std::mutex> lock(RCTEarlyRendersMutex());
    earlyRenders.swap(RCTEarlyRenders());
    RCTEarlyQueuedStates().clear();
  }

  NSHashTable<RCTParagraphTextView *> *pending = RCTPendingTextViews();
  if (pending.count == 0) {
    return;
  }
  NSArray<RCTParagraphTextView *> *allViews = pending.allObjects;
  [pending removeAllObjects];

  NSMutableArray<RCTParagraphTextView *> *views = [NSMutableArray arrayWithCapacity:allViews.count];
  std::vector<RCTParagraphRenderInput> inputs;
  inputs.reserve(allViews.count);
  for (RCTParagraphTextView *view in allViews) {
    auto input = [view _renderInput];
    auto early = input.state ? earlyRenders.find(input.state.get()) : earlyRenders.end();
    if (early != earlyRenders.end() && early->second.input == input) {
      [view _setPreparedImage:early->second.image highlightPath:early->second.highlightPath forInput:input];
      continue;
    }
    [views addObject:view];
    inputs.push_back(input);
  }
  if (views.count == 0) {
    return;
  }

  TraceSection s("RCTParagraphPrerenderPendingTextViews", "count", (int)views.count);
  std::vector<UIImage *> images(views.count, nil);
  std::vector<UIBezierPath *> highlightPaths(views.count, nil);
  auto *inputsPtr = inputs.data();
  auto *imagesPtr = images.data();
  auto *pathsPtr = highlightPaths.data();
  dispatch_apply(views.count, DISPATCH_APPLY_AUTO, ^(size_t i) {
    @autoreleasepool {
      UIBezierPath *path = nil;
      UIImage *image = RCTRenderParagraph(inputsPtr[i], &path);
      // Each iteration writes only its own slot.
      imagesPtr[i] = image;
      pathsPtr[i] = path;
    }
  });
  for (NSUInteger i = 0; i < views.count; i++) {
    [views[i] _setPreparedImage:images[i] highlightPath:highlightPaths[i] forInput:inputs[i]];
  }
}
