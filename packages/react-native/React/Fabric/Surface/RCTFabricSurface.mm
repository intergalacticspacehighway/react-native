/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#import "RCTFabricSurface.h"

// Startup benchmark marks (bench only): the app defines RNStartupMark; without it, nothing happens.
extern "C" __attribute__((weak)) void RNStartupMark(const char *name);
#define RN_STARTUP_MARK(n) \
  do {                     \
    if (RNStartupMark)     \
      RNStartupMark(n);    \
  } while (0)

#import <mutex>

#import <React/RCTAssert.h>
#import <React/RCTConstants.h>
#import <React/RCTConversions.h>
#import <React/RCTI18nUtil.h>
#import <React/RCTMountingManager.h>
#import <React/RCTSurfaceDelegate.h>
#import <React/RCTSurfaceRootView.h>
#import <React/RCTSurfaceTouchHandler.h>
#import <React/RCTSurfaceView+Internal.h>
#import <React/RCTSurfaceView.h>
#import <React/RCTUIManagerUtils.h>
#import <React/RCTUtils.h>
#import <react/renderer/core/ReactRootViewTagGenerator.h>
#import <react/renderer/mounting/MountingCoordinator.h>
#import <react/utils/FollyConvert.h>

#import "RCTSurfacePresenter.h"

using namespace facebook::react;

@implementation RCTFabricSurface {
  __weak RCTSurfacePresenter *_surfacePresenter;

  // `SurfaceHandler` is a thread-safe object, so we don't need additional synchronization.
  // Objective-C++ classes cannot have instance variables without default constructors,
  // hence we wrap a value into `optional` to workaround it.
  std::optional<SurfaceHandler> _surfaceHandler;

  std::mutex _surfaceMutex;
  BOOL _startPending;
  // Main thread only.
  BOOL _rootViewAttached;

  // Can be accessed from the main thread only.
  RCTSurfaceView *_Nullable _view;
#if !TARGET_OS_TV
  RCTSurfaceTouchHandler *_Nullable _touchHandler;
#endif
}

@synthesize delegate = _delegate;

- (instancetype)initWithSurfacePresenter:(RCTSurfacePresenter *)surfacePresenter
                              moduleName:(NSString *)moduleName
                       initialProperties:(NSDictionary *)initialProperties
{
  if (self = [super init]) {
    _surfacePresenter = surfacePresenter;

    _surfaceHandler.emplace(RCTStringFromNSString(moduleName), getNextRootViewTag());
    _surfaceHandler->setProps(convertIdToFollyDynamic(initialProperties));

    [_surfacePresenter registerSurface:self];

    [self setMinimumSize:CGSizeZero maximumSize:RCTViewportSize()];

    [self _updateLayoutContext];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleContentSizeCategoryDidChangeNotification:)
                                                 name:UIContentSizeCategoryDidChangeNotification
                                               object:nil];
  }

  return self;
}

- (void)resetWithSurfacePresenter:(RCTSurfacePresenter *)surfacePresenter
{
  _view = nil;
  _rootViewAttached = NO;
  _surfacePresenter = surfacePresenter;
  [_surfacePresenter registerSurface:self];
}

- (void)dealloc
{
  [_surfacePresenter unregisterSurface:self];
}

#pragma mark - Life-cycle management

- (void)start
{
  static const BOOL oldStart = getenv("BENCH_OLD_START") != nullptr; // bench A/B only
  if (oldStart) {
    [self _startOld];
    return;
  }
  {
    std::lock_guard<std::mutex> lock(_surfaceMutex);

    RN_STARTUP_MARK(RCTIsMainQueue() ? "surfaceStartMainQ" : "surfaceStartOffMainQ");
    if (_surfaceHandler->getStatus() != SurfaceHandler::Status::Registered) {
      RN_STARTUP_MARK("surfaceStartRefusedStatus");
      return;
    }

    // Start the surface on this thread. `runApplication` then runs on the JavaScript thread as soon as
    // the bundle has run; it does not wait for the main thread, which UIKit keeps busy during app launch.
    // Only the root view needs the main thread: it is attached there, before the first mount
    // (mount transactions reach the main queue after this block).
    _startPending = NO;
    _surfaceHandler->start();
    [_surfacePresenter setupAnimationDriverWithSurfaceHandler:*_surfaceHandler];
    RN_STARTUP_MARK("surfaceStarted");
  }

  if ([NSThread isMainThread]) {
    [self attachRootViewIfNeeded];
    [self _propagateStageChange];
  } else {
    dispatch_async(dispatch_get_main_queue(), ^{
      [self attachRootViewIfNeeded];
      [self _propagateStageChange];
    });
  }
}

/// Bench A/B only: the start before this change (always through the main queue).
- (void)_startOld
{
  {
    std::lock_guard<std::mutex> lock(_surfaceMutex);
    if (_startPending || _surfaceHandler->getStatus() != SurfaceHandler::Status::Registered) {
      return;
    }
    _startPending = YES;
  }
  RCTExecuteOnMainQueue(^{
    {
      std::lock_guard<std::mutex> lock(self->_surfaceMutex);
      if (!self->_startPending || self->_surfaceHandler->getStatus() != SurfaceHandler::Status::Registered) {
        self->_startPending = NO;
        return;
      }
      self->_surfaceHandler->start();
      self->_startPending = NO;
      [self->_surfacePresenter setupAnimationDriverWithSurfaceHandler:*self->_surfaceHandler];
    }
    [self attachRootViewIfNeeded];
    [self _propagateStageChange];
  });
}

/// Main thread only. Adds the root component view of the surface to the surface view, once.
- (void)attachRootViewIfNeeded
{
  RCTAssert([NSThread isMainThread], @"Must be called on the main thread");
  if (_rootViewAttached || _surfaceHandler->getStatus() != SurfaceHandler::Status::Running) {
    return;
  }
  _rootViewAttached = YES;
  [_surfacePresenter.mountingManager attachSurfaceToView:self.view surfaceId:_surfaceHandler->getSurfaceId()];
}

- (void)startSynchronously
{
  RCTAssertMainQueue();
  BOOL alreadyRunning = NO;
  {
    std::lock_guard<std::mutex> lock(_surfaceMutex);

    auto status = _surfaceHandler->getStatus();
    if (status == SurfaceHandler::Status::Running) {
      alreadyRunning = YES;
    } else if (status != SurfaceHandler::Status::Registered) {
      return;
    } else {
      // A `-start` may already be queued on the main queue (RCTHost calls it once the bundle has run).
      // Take it over: the queued block does nothing when `_startPending` is NO.
      _startPending = NO;
      _surfaceHandler->startWithoutRunningApplication();
      [self attachRootViewIfNeeded];
      [_surfacePresenter setupAnimationDriverWithSurfaceHandler:*_surfaceHandler];
    }
  }

  if (alreadyRunning) {
    // The JavaScript thread renders the application: wait for that render and mount it.
    [self mountFirstRenderSynchronously];
    return;
  }

  [self _propagateStageChange];

  // Outside `_surfaceMutex`: the JavaScript thread calls `-start` (which takes
  // the mutex) when the bundle is loaded, while this thread waits for it.
  _surfaceHandler->runApplicationSynchronously();
}

- (void)mountFirstRenderSynchronously
{
  RCTAssertMainQueue();
  BOOL startedHere = NO;
  {
    std::lock_guard<std::mutex> lock(_surfaceMutex);
    auto status = _surfaceHandler->getStatus();
    if (status == SurfaceHandler::Status::Registered) {
      // `-start` ran before the surface was registered with the presenter (or is still queued): start it now.
      _startPending = NO;
      _surfaceHandler->start();
      [_surfacePresenter setupAnimationDriverWithSurfaceHandler:*_surfaceHandler];
      startedHere = YES;
    } else if (status != SurfaceHandler::Status::Running) {
      // Not registered yet: the normal asynchronous start shows the first render.
      RN_STARTUP_MARK("mountSkipped");
      return;
    }
  }
  if (startedHere) {
    [self _propagateStageChange];
  }
  // `-start` may have run on another thread, with the attach still queued on the main queue.
  [self attachRootViewIfNeeded];
  // While the JavaScript thread renders, this thread is free: create the views the mount will need.
  if (auto pendingCoordinator = _surfaceHandler->getMountingCoordinator()) {
    RN_STARTUP_MARK("preallocStart");
    [_surfacePresenter.mountingManager preallocateViewsWhile:^BOOL {
      return !pendingCoordinator->hasPendingTransactions();
    }
                                                        inWindow:_view.window];
    RN_STARTUP_MARK("preallocEnd");
  }
  // Outside `_surfaceMutex`, for the same reason as in `startSynchronously`.
  RN_STARTUP_MARK("waitStart");
  _surfaceHandler->waitForPendingRenderingSynchronously();
  RN_STARTUP_MARK("waitEnd");
  auto mountingCoordinator = _surfaceHandler->getMountingCoordinator();
  if (mountingCoordinator) {
    // On the main thread, this mounts now.
    [_surfacePresenter.mountingManager scheduleTransaction:mountingCoordinator];
  }
  RN_STARTUP_MARK("mountEnd");
}

- (void)stop
{
  std::lock_guard<std::mutex> lock(_surfaceMutex);

  _startPending = NO;

  if (_surfaceHandler->getStatus() != SurfaceHandler::Status::Running) {
    return;
  }

  _surfaceHandler->stop();
  [self _propagateStageChange];

  auto surfaceId = _surfaceHandler->getSurfaceId();
  RCTExecuteOnMainQueue(^{
    if (!self->_rootViewAttached) {
      return;
    }
    self->_rootViewAttached = NO;
    [self->_surfacePresenter.mountingManager detachSurfaceFromView:self.view surfaceId:surfaceId];
  });
}

#pragma mark - Immutable Properties (no need to enforce synchronization)

- (NSString *)moduleName
{
  return RCTNSStringFromString(_surfaceHandler->getModuleName());
}

#pragma mark - Main-Threaded Routines

- (RCTSurfaceView *)view
{
  RCTAssertMainQueue();

  if (!_view) {
    _view = [[RCTSurfaceView alloc] initWithSurface:self];
    [self _updateLayoutContext];
#if !TARGET_OS_TV
    _touchHandler = [RCTSurfaceTouchHandler new];
    [_touchHandler attachToView:_view];
#endif
  }

  return _view;
}

#pragma mark - Stage management

- (RCTSurfaceStage)stage
{
  return _surfaceHandler->getStatus() == SurfaceHandler::Status::Running ? RCTSurfaceStageRunning
                                                                         : RCTSurfaceStagePreparing;
}

- (void)_propagateStageChange
{
  RCTSurfaceStage stage = self.stage;

  // Notifying the `delegate`
  id<RCTSurfaceDelegate> delegate = self.delegate;
  if ([delegate respondsToSelector:@selector(surface:didChangeStage:)]) {
    [delegate surface:(RCTSurface *)self didChangeStage:stage];
  }
}

- (void)_updateLayoutContext
{
  auto layoutConstraints = _surfaceHandler->getLayoutConstraints();
  layoutConstraints.layoutDirection = RCTLayoutDirection([[RCTI18nUtil sharedInstance] isRTL]);

  auto layoutContext = _surfaceHandler->getLayoutContext();

  layoutContext.pointScaleFactor = RCTScreenScale();
  layoutContext.swapLeftAndRightInRTL =
      [[RCTI18nUtil sharedInstance] isRTL] && [[RCTI18nUtil sharedInstance] doLeftAndRightSwapInRTL];
  layoutContext.fontSizeMultiplier = RCTFontSizeMultiplier();

  _surfaceHandler->constraintLayout(layoutConstraints, layoutContext);
}

#pragma mark - Properties Management

- (NSDictionary *)properties
{
  return convertFollyDynamicToId(_surfaceHandler->getProps());
}

- (void)setProperties:(NSDictionary *)properties
{
  _surfaceHandler->setProps(convertIdToFollyDynamic(properties));
}

#pragma mark - Layout

- (void)setMinimumSize:(CGSize)minimumSize maximumSize:(CGSize)maximumSize viewportOffset:(CGPoint)viewportOffset
{
  auto layoutConstraints = _surfaceHandler->getLayoutConstraints();
  auto layoutContext = _surfaceHandler->getLayoutContext();

  layoutConstraints.minimumSize = RCTSizeFromCGSize(minimumSize);
  layoutConstraints.maximumSize = RCTSizeFromCGSize(maximumSize);

  if (!isnan(viewportOffset.x) && !isnan(viewportOffset.y)) {
    layoutContext.viewportOffset = RCTPointFromCGPoint(viewportOffset);
  }
  layoutContext.viewportSize = layoutConstraints.maximumSize;

  _surfaceHandler->constraintLayout(layoutConstraints, layoutContext);
}

- (void)setMinimumSize:(CGSize)minimumSize maximumSize:(CGSize)maximumSize
{
  [self setMinimumSize:minimumSize maximumSize:maximumSize viewportOffset:CGPointMake(NAN, NAN)];
}

- (void)setSize:(CGSize)size
{
  [self setMinimumSize:size maximumSize:size];
}

- (CGSize)sizeThatFitsMinimumSize:(CGSize)minimumSize maximumSize:(CGSize)maximumSize
{
  auto layoutConstraints = _surfaceHandler->getLayoutConstraints();
  auto layoutContext = _surfaceHandler->getLayoutContext();

  layoutConstraints.minimumSize = RCTSizeFromCGSize(minimumSize);
  layoutConstraints.maximumSize = RCTSizeFromCGSize(maximumSize);

  layoutContext.viewportSize = layoutConstraints.maximumSize;

  return RCTCGSizeFromSize(_surfaceHandler->measure(layoutConstraints, layoutContext));
}

- (CGSize)minimumSize
{
  return RCTCGSizeFromSize(_surfaceHandler->getLayoutConstraints().minimumSize);
}

- (CGSize)maximumSize
{
  return RCTCGSizeFromSize(_surfaceHandler->getLayoutConstraints().maximumSize);
}

- (CGPoint)viewportOffset
{
  return RCTCGPointFromPoint(_surfaceHandler->getLayoutContext().viewportOffset);
}

#pragma mark - Synchronous Waiting

- (BOOL)synchronouslyWaitFor:(NSTimeInterval)timeout
{
  auto mountingCoordinator = _surfaceHandler->getMountingCoordinator();

  if (!mountingCoordinator) {
    return NO;
  }

  if (!mountingCoordinator->waitForTransaction(std::chrono::duration<NSTimeInterval>(timeout))) {
    return NO;
  }

  [_surfacePresenter.mountingManager scheduleTransaction:mountingCoordinator];

  return YES;
}

- (void)handleContentSizeCategoryDidChangeNotification:(NSNotification *)notification
{
  [self _updateLayoutContext];
}

#pragma mark - Private

- (const SurfaceHandler &)surfaceHandler;
{
  return *_surfaceHandler;
}

- (NSNumber *)rootViewTag
{
  return @(_surfaceHandler->getSurfaceId());
}

- (NSInteger)rootTag
{
  return (NSInteger)(_surfaceHandler->getSurfaceId());
}

@end
