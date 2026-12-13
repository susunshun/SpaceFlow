#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

typedef NS_ENUM(uint32_t, SFDockPhase) {
    SFDockPhaseBegan = 1,
    SFDockPhaseChanged = 2,
    SFDockPhaseEnded = 4,
    SFDockPhaseCancelled = 8,
};

/// Runs a local event round-trip without posting to the window server.
NSString * _Nullable SFValidateDockEvents(BOOL useHID);

/// Returns whether an event was constructed and submitted. CGEventPost has no delivery receipt.
BOOL SFPostDockEvent(BOOL useHID, SFDockPhase phase, double progress, double velocity, CGPoint origin);
