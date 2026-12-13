#import "DockEvent.h"

#include <dlfcn.h>
#include <float.h>
#include <mach/mach_time.h>

/// Private Objective-C view of IOHIDEvent on macOS. Resolved through the runtime.
@protocol SFHIDEvent <NSObject>
- (instancetype)initWithType:(uint32_t)type timestamp:(uint64_t)timestamp senderID:(uint64_t)senderID;
- (void)setIntegerValue:(CFIndex)value forField:(uint32_t)field;
- (CFIndex)integerValueForField:(uint32_t)field;
- (void)setDoubleValue:(double)value forField:(uint32_t)field;
- (double)doubleValueForField:(uint32_t)field;
- (void)appendEvent:(id<SFHIDEvent>)event;
@property(nonatomic) uint32_t options;
@property(nonatomic, readonly) uint32_t type;
@property(nonatomic, readonly) NSArray<id<SFHIDEvent>> *children;
@end

static void (*attachHID)(CGEventRef, CFTypeRef);
static CFTypeRef (*copyHID)(CGEventRef);
static Class hidEventClass;

enum {
    SFGestureEvent = 29, SFDockControlEvent = 30,
    SFVelocityType = 9, SFDockSwipeType = 23, SFHorizontal = 1, SFDockPrimary = 3,
    SFMotionField = (SFDockSwipeType << 16) | 1,
    SFProgressField = (SFDockSwipeType << 16) | 2,
    SFFlavorField = (SFDockSwipeType << 16) | 5,
    SFVelocityX = SFVelocityType << 16,
    SFVelocityY = (SFVelocityType << 16) | 1,
    SFPhaseShift = 24
};

static BOOL IsTerminal(SFDockPhase phase) {
    return phase == SFDockPhaseEnded || phase == SFDockPhaseCancelled;
}

static NSString *LoadHID(void) {
    static NSString *failure;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *ioKit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY | RTLD_LOCAL);
        void *skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL);
        if (skyLight) {
            attachHID = dlsym(skyLight, "SLEventSetIOHIDEvent");
            copyHID = dlsym(skyLight, "SLEventCopyIOHIDEvent");
        }
        hidEventClass = ioKit ? NSClassFromString(@"HIDEvent") : Nil;
        if (!attachHID || !copyHID || !hidEventClass) {
            failure = @"HIDEvent / SLEventSetIOHIDEvent / SLEventCopyIOHIDEvent を利用できません。";
            return;
        }
        const SEL selectors[] = {
            @selector(initWithType:timestamp:senderID:), @selector(setOptions:), @selector(options),
            @selector(setIntegerValue:forField:), @selector(integerValueForField:), @selector(type),
            @selector(setDoubleValue:forField:), @selector(doubleValueForField:),
            @selector(appendEvent:), @selector(children)
        };
        for (size_t index = 0; index < sizeof(selectors) / sizeof(selectors[0]); index++) {
            if (![hidEventClass instancesRespondToSelector:selectors[index]]) {
                failure = [@"HIDEvent の未対応メソッド " stringByAppendingString:NSStringFromSelector(selectors[index])];
                break;
            }
        }
    });
    return failure;
}

static BOOL AttachSwipe(CGEventRef event, SFDockPhase phase, double progress, double velocity) {
    if (!attachHID || !hidEventClass) return NO;
    uint64_t timestamp = mach_absolute_time();
    id<SFHIDEvent> swipe = [[hidEventClass alloc] initWithType:SFDockSwipeType timestamp:timestamp senderID:0];
    if (!swipe) return NO;
    swipe.options = (uint32_t)phase << SFPhaseShift;
    [swipe setIntegerValue:SFHorizontal forField:SFMotionField];
    [swipe setIntegerValue:SFDockPrimary forField:SFFlavorField];
    [swipe setDoubleValue:progress forField:SFProgressField];
    if (IsTerminal(phase)) {
        id<SFHIDEvent> exitVelocity = [[hidEventClass alloc] initWithType:SFVelocityType timestamp:timestamp senderID:0];
        if (!exitVelocity) return NO;
        [exitVelocity setDoubleValue:velocity forField:SFVelocityX];
        [exitVelocity setDoubleValue:velocity forField:SFVelocityY];
        [swipe appendEvent:exitVelocity];
    }
    attachHID(event, (__bridge CFTypeRef)swipe);
    return YES;
}

static CGEventRef NewDockEvent(BOOL useHID, SFDockPhase phase, double progress, double velocity, CGPoint origin) {
    CGEventRef event = CGEventCreate(NULL);
    if (!event) return NULL;
    CGEventSetType(event, SFDockControlEvent);
    CGEventSetLocation(event, origin);
    CGEventSetFlags(event, 0);

    if (useHID) {
        if (AttachSwipe(event, phase, progress, velocity)) return event;
        CFRelease(event);
        return NULL;
    }

    // Legacy field identifiers and encodings documented by dockswipe (see THIRD-PARTY-NOTICES).
    union { float value; uint32_t bits; } encodedProgress = { .value = (float)progress };
    CGEventSetIntegerValueField(event, 110, SFDockSwipeType);
    CGEventSetIntegerValueField(event, 123, SFHorizontal);
    CGEventSetIntegerValueField(event, 165, SFHorizontal);
    CGEventSetDoubleValueField(event, 119, FLT_TRUE_MIN);
    CGEventSetDoubleValueField(event, 139, FLT_TRUE_MIN);
    CGEventSetIntegerValueField(event, 41, 33231);
    CGEventSetDoubleValueField(event, 124, progress);
    CGEventSetIntegerValueField(event, 135, encodedProgress.bits);
    CGEventSetIntegerValueField(event, 132, phase);
    CGEventSetIntegerValueField(event, 134, phase);
    CGEventSetIntegerValueField(event, 136, 0);
    if (IsTerminal(phase)) {
        CGEventSetDoubleValueField(event, 129, velocity);
        CGEventSetDoubleValueField(event, 130, velocity);
    }
    return event;
}

BOOL SFPostDockEvent(BOOL useHID, SFDockPhase phase, double progress, double velocity, CGPoint origin) {
    CGEventRef event = NewDockEvent(useHID, phase, progress, velocity, origin);
    if (!event) return NO;

    CGEventRef companion = useHID ? NULL : CGEventCreate(NULL);
    if (!useHID && !companion) {
        CFRelease(event);
        return NO;
    }
    CGEventPost(kCGSessionEventTap, event);
    if (companion) {
        CGEventSetType(companion, SFGestureEvent);
        CGEventSetLocation(companion, origin);
        CGEventSetFlags(companion, 0);
        CGEventSetIntegerValueField(companion, 41, 33231);
        CGEventPost(kCGSessionEventTap, companion);
        CFRelease(companion);
    }
    CFRelease(event);
    return YES;
}

NSString *SFValidateDockEvents(BOOL useHID) {
    if (useHID) {
        NSString *failure = LoadHID();
        if (failure) return failure;
    }
    const SFDockPhase phases[] = { SFDockPhaseBegan, SFDockPhaseChanged, SFDockPhaseEnded, SFDockPhaseCancelled };
    const double progresses[] = { 0.015625, 0.375, 0.75, -0.25 };
    const double velocities[] = { 0, 0, 1.5, -0.5 };
    for (size_t index = 0; index < sizeof(phases) / sizeof(phases[0]); index++) {
        SFDockPhase phase = phases[index];
        double progress = progresses[index];
        double velocity = velocities[index];
        CGPoint origin = CGPointMake(100, 50);
        CGEventRef original = NewDockEvent(useHID, phase, progress, velocity, origin);
        if (!original) return @"Dock Swipeイベントを生成できません。";
        CFDataRef data = CGEventCreateData(NULL, original);
        CFRelease(original);
        if (!data) return @"Dock Swipeイベントをシリアライズできません。";
        CGEventRef event = CGEventCreateFromData(NULL, data);
        CFRelease(data);
        if (!event) return @"Dock Swipeイベントをデシリアライズできません。";

        BOOL valid = CGEventGetType(event) == SFDockControlEvent &&
            CGPointEqualToPoint(CGEventGetLocation(event), origin);
        if (useHID) {
            // The payload must remain readable after AttachSwipe releases its local references.
            id<SFHIDEvent> swipe = CFBridgingRelease(copyHID(event));
            valid = valid && swipe.type == SFDockSwipeType && (swipe.options >> SFPhaseShift) == phase
                && [swipe integerValueForField:SFMotionField] == SFHorizontal
                && [swipe integerValueForField:SFFlavorField] == SFDockPrimary
                && [swipe doubleValueForField:SFProgressField] == progress;
            if (IsTerminal(phase)) {
                id<SFHIDEvent> child = swipe.children.firstObject;
                valid = valid && child.type == SFVelocityType
                    && [child doubleValueForField:SFVelocityX] == velocity
                    && [child doubleValueForField:SFVelocityY] == velocity;
            } else {
                valid = valid && swipe.children.count == 0;
            }
        } else {
            valid = valid && CGEventGetIntegerValueField(event, 110) == SFDockSwipeType
                && CGEventGetIntegerValueField(event, 123) == SFHorizontal
                && CGEventGetIntegerValueField(event, 132) == phase
                && CGEventGetDoubleValueField(event, 124) == progress
                && CGEventGetDoubleValueField(event, 129) == velocity;
        }
        CFRelease(event);
        if (!valid) return [NSString stringWithFormat:@"Dock Swipeイベントの読み戻しに失敗しました（phase %u）。", phase];
    }
    return nil;
}
