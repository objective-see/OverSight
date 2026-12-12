//
//  file: EventLogic.h
//  project: OverSight
//  description: pure decision logic, factored out of AVMonitor (header)
//               no devices, notifications, or UI: so it can be unit tested
//

#ifndef EventLogic_h
#define EventLogic_h

@import Cocoa;
@import Foundation;

#import "Event.h"

/* ATTRIBUTIONS */

//result of comparing previous vs. current attributions (pids using a device)
@interface AttributionChange : NSObject

//did the list change?
@property BOOL hasChanges;

//on: new pids appeared, off: changes, but nothing new
@property NSControlStateValue state;

//pids that newly appeared, in order
@property(nonatomic, retain)NSArray<NSNumber*>* insertedPIDs;

@end

//compare attributions
// returns nil if either list is nil (e.g. first time, nothing to compare)
AttributionChange* diffAttributions(NSArray* previous, NSArray* current);

/* NOTIFICATIONS */

//decides if an event should be shown
// returns NOTIFICATION_SPURIOUS, NOTIFICATION_SKIPPED, or NOTIFICATION_DELIVER
@interface NotificationFilter : NSObject

//user preferences
@property(nonatomic, retain)NSUserDefaults* defaults;

//unique ids of built-in devices
@property(nonatomic, copy)NSString* builtInMicID;
@property(nonatomic, copy)NSString* builtInCameraID;

//unique ids of devices that last turned off
@property(nonatomic, copy)NSString* lastMicOffID;
@property(nonatomic, copy)NSString* lastCameraOffID;

//decide
// deviceID: unique id of event's device, lastEvent: previous event for same device
-(NSInteger)decisionForEvent:(Event*)event deviceID:(NSString*)deviceID lastEvent:(Event*)lastEvent;

@end

/* USER ACTION */

//arguments for /bin/bash, to run user's action
// path and args are passed as positional parameters, so never parsed by the shell
NSArray<NSString*>* userActionArguments(NSString* actionPath, BOOL passArgs, int deviceType, NSControlStateValue state, NSNumber* pid, NSUInteger activeCount);

#endif
