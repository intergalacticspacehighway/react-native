/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#define RN_ALLOW_FRAMEWORKS

#import <QuartzCore/QuartzCore.h>
#import <XCTest/XCTest.h>

#import <React/RCTMountingManager.h>
#import <react/renderer/components/root/RootComponentDescriptor.h>
#import <react/renderer/mounting/MountingCoordinator.h>
#import <react/renderer/mounting/ShadowTreeRevision.h>

using namespace facebook::react;

namespace {

static std::shared_ptr<const MountingCoordinator> makeMountingCoordinator(SurfaceId surfaceId)
{
  auto contextContainer = std::make_shared<const ContextContainer>();
  auto descriptor = RootComponentDescriptor(
      ComponentDescriptorParameters{
          .eventDispatcher = EventDispatcher::Weak{},
          .contextContainer = contextContainer,
          .flavor = nullptr,
      });
  auto family = descriptor.createFamily({
      .tag = surfaceId,
      .surfaceId = surfaceId,
      .instanceHandle = nullptr,
  });
  auto rootNode = std::static_pointer_cast<const RootShadowNode>(descriptor.createShadowNode(
      ShadowNodeFragment{
          .props = RootShadowNode::defaultSharedProps(),
          .children = ShadowNode::emptySharedShadowNodeSharedList(),
          .state = descriptor.createInitialState(RootShadowNode::defaultSharedProps(), family),
      },
      family));
  return std::make_shared<const MountingCoordinator>(ShadowTreeRevision{rootNode, 0, {}});
}

} // namespace

@interface RCTMountingManager (Testing)
- (BOOL)_isFrameStartMountingEnabled;
- (void)initiateTransaction:(const MountingCoordinator &)mountingCoordinator;
- (void)synchronouslyDispatchCommandOnUIThread:(ReactTag)reactTag
                                   commandName:(NSString *)commandName
                                          args:(NSArray *)args;
- (void)synchronouslyDispatchAccessbilityEventOnUIThread:(ReactTag)reactTag eventType:(NSString *)eventType;
@end

@interface RCTRecordingMountingManager : RCTMountingManager
@property (nonatomic, assign) BOOL frameStartMountingEnabled;
@property (nonatomic, strong, readonly) NSMutableArray<NSString *> *events;
@property (nonatomic, copy) void (^onEvent)(NSString *event);
@end

@implementation RCTRecordingMountingManager

- (instancetype)init
{
  if (self = [super init]) {
    _events = [NSMutableArray new];
  }
  return self;
}

- (BOOL)_isFrameStartMountingEnabled
{
  return _frameStartMountingEnabled;
}

- (void)_recordEvent:(NSString *)event
{
  XCTAssertTrue([NSThread isMainThread]);
  [_events addObject:event];
  if (_onEvent != nil) {
    _onEvent(event);
  }
}

- (void)initiateTransaction:(const MountingCoordinator &)mountingCoordinator
{
  [self _recordEvent:[NSString stringWithFormat:@"tx:%d", mountingCoordinator.getSurfaceId()]];
}

- (void)synchronouslyDispatchCommandOnUIThread:(ReactTag)reactTag
                                   commandName:(NSString *)commandName
                                          args:(NSArray *)args
{
  [self _recordEvent:[NSString stringWithFormat:@"cmd:%ld:%@", (long)reactTag, commandName]];
}

- (void)synchronouslyDispatchAccessbilityEventOnUIThread:(ReactTag)reactTag eventType:(NSString *)eventType
{
  [self _recordEvent:[NSString stringWithFormat:@"a11y:%ld:%@", (long)reactTag, eventType]];
}

@end

@interface RCTMountingManagerTests : XCTestCase
@end

@implementation RCTMountingManagerTests

- (void)runOffMainThread:(dispatch_block_t)work
{
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    work();
    dispatch_semaphore_signal(done);
  });
  XCTAssertEqual(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)), 0);
}

- (void)testAsyncTransactionsCoalesceToSingleFrameStartMountAndPauseDisplayLink
{
  RCTRecordingMountingManager *manager = [RCTRecordingMountingManager new];
  manager.frameStartMountingEnabled = YES;
  auto coordinator = makeMountingCoordinator(1);

  XCTestExpectation *mounted = [self expectationWithDescription:@"Transaction mounted at frame start"];
  manager.onEvent = ^(NSString *event) {
    if ([event isEqualToString:@"tx:1"]) {
      [mounted fulfill];
    }
  };

  [self runOffMainThread:^{
    [manager scheduleTransaction:coordinator];
    [manager scheduleTransaction:coordinator];
    [manager scheduleTransaction:coordinator];
  }];

  [self waitForExpectations:@[ mounted ] timeout:3.0];

  XCTAssertEqualObjects(manager.events, (@[ @"tx:1" ]));
  CADisplayLink *displayLink = [manager valueForKey:@"displayLink"];
  XCTAssertNotNil(displayLink);
  XCTAssertTrue(displayLink.paused);
}

- (void)testAsyncCommandsPreserveFIFOOrderRelativeToQueuedTransactions
{
  RCTRecordingMountingManager *manager = [RCTRecordingMountingManager new];
  manager.frameStartMountingEnabled = YES;
  auto coordinator = makeMountingCoordinator(1);

  XCTestExpectation *allFlushed = [self expectationWithDescription:@"All queued operations flushed in order"];
  manager.onEvent = ^(NSString *event) {
    if ([event isEqualToString:@"a11y:42:focus"]) {
      [allFlushed fulfill];
    }
  };

  [self runOffMainThread:^{
    [manager scheduleTransaction:coordinator];
    [manager dispatchCommand:42 commandName:@"focus" args:@[]];
    [manager scheduleTransaction:coordinator];
    [manager sendAccessibilityEvent:42 eventType:@"focus"];
  }];

  [self waitForExpectations:@[ allFlushed ] timeout:3.0];

  NSArray<NSString *> *expected = @[
    @"tx:1",
    @"cmd:42:focus",
    @"tx:1",
    @"a11y:42:focus",
  ];
  XCTAssertEqualObjects(manager.events, expected);
}

- (void)testMultiSurfaceTransactionsCoalescePerSurface
{
  RCTRecordingMountingManager *manager = [RCTRecordingMountingManager new];
  manager.frameStartMountingEnabled = YES;
  auto coordinator1 = makeMountingCoordinator(1);
  auto coordinator11 = makeMountingCoordinator(11);

  XCTestExpectation *allMounted = [self expectationWithDescription:@"Both surfaces mounted"];
  manager.onEvent = ^(NSString *event) {
    if ([event isEqualToString:@"tx:11"]) {
      [allMounted fulfill];
    }
  };

  [self runOffMainThread:^{
    [manager scheduleTransaction:coordinator1];
    [manager scheduleTransaction:coordinator11];
    [manager scheduleTransaction:coordinator1];
    [manager scheduleTransaction:coordinator11];
  }];

  [self waitForExpectations:@[ allMounted ] timeout:3.0];

  XCTAssertEqualObjects(manager.events, (@[ @"tx:1", @"tx:11" ]));
}

- (void)testSynchronousMainThreadOperationFlushesPendingAsyncOperationsFirst
{
  RCTRecordingMountingManager *manager = [RCTRecordingMountingManager new];
  manager.frameStartMountingEnabled = YES;
  auto coordinator = makeMountingCoordinator(1);

  [self runOffMainThread:^{
    [manager scheduleTransaction:coordinator];
  }];

  // Immediately issue a synchronous main-thread command before CADisplayLink fires.
  [manager dispatchCommand:42 commandName:@"scrollTo" args:@[]];

  XCTAssertEqualObjects(manager.events, (@[ @"tx:1", @"cmd:42:scrollTo" ]));
}

- (void)testFlagDisabledUsesLegacyMainQueueDispatchWithoutDisplayLink
{
  RCTRecordingMountingManager *manager = [RCTRecordingMountingManager new];
  manager.frameStartMountingEnabled = NO;
  auto coordinator = makeMountingCoordinator(1);

  XCTestExpectation *mounted = [self expectationWithDescription:@"Transaction mounted via main queue"];
  manager.onEvent = ^(NSString *event) {
    if ([event isEqualToString:@"tx:1"]) {
      [mounted fulfill];
    }
  };

  [self runOffMainThread:^{
    [manager scheduleTransaction:coordinator];
  }];

  [self waitForExpectations:@[ mounted ] timeout:3.0];

  XCTAssertEqualObjects(manager.events, (@[ @"tx:1" ]));
  XCTAssertNil([manager valueForKey:@"displayLink"]);
}

- (void)testDeallocatesWithoutRetainCycleAfterDisplayLinkUsage
{
  __weak RCTRecordingMountingManager *weakManager = nil;
  @autoreleasepool {
    RCTRecordingMountingManager *manager = [RCTRecordingMountingManager new];
    manager.frameStartMountingEnabled = YES;
    weakManager = manager;
    auto coordinator = makeMountingCoordinator(1);

    XCTestExpectation *mounted = [self expectationWithDescription:@"Mounted before release"];
    manager.onEvent = ^(NSString *event) {
      if ([event isEqualToString:@"tx:1"]) {
        [mounted fulfill];
      }
    };

    [self runOffMainThread:^{
      [manager scheduleTransaction:coordinator];
    }];

    [self waitForExpectations:@[ mounted ] timeout:3.0];
  }

  XCTAssertNil(weakManager);
}

@end
