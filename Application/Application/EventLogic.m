//
//  file: EventLogic.m
//  project: OverSight
//  description: pure decision logic, factored out of AVMonitor
//               no devices, notifications, or UI: so it can be unit tested
//

@import OSLog;

#import "consts.h"
#import "EventLogic.h"

/* GLOBALS */

//log handle
extern os_log_t logHandle;

@implementation AttributionChange
@end

//compare attributions
AttributionChange* diffAttributions(NSArray* previous, NSArray* current)
{
    //change
    AttributionChange* change = nil;

    //differences
    NSOrderedCollectionDifference* differences = nil;

    //inserted pids
    NSMutableArray* inserted = nil;

    //nothing to compare?
    if( (nil == previous) ||
        (nil == current) )
    {
        //bail
        goto bail;
    }

    //diff
    differences = [current differenceFromArray:previous];

    //collect insertions
    inserted = [NSMutableArray array];
    for(NSOrderedCollectionChange* insertion in differences.insertions)
    {
        //add
        [inserted addObject:insertion.object];
    }

    //init change
    change = [[AttributionChange alloc] init];
    change.hasChanges = differences.hasChanges;
    change.insertedPIDs = inserted;

    //no insertions: off
    // note: also the case when some (but not all) pids went away
    change.state = (0 == inserted.count) ? NSControlStateValueOff : NSControlStateValueOn;

bail:

    return change;
}

@implementation NotificationFilter

//decide
-(NSInteger)decisionForEvent:(Event*)event deviceID:(NSString*)deviceID lastEvent:(Event*)lastEvent
{
    //disabled?
    // really shouldn't ever get here, but can't hurt to check
    if(YES == [self.defaults boolForKey:PREF_IS_DISABLED])
    {
        //dbg msg
        os_log_debug(logHandle, "disable is set, so ignoring event");

        return NOTIFICATION_SPURIOUS;
    }

    //inactive alerting off?
    // ignore if event is an inactive/off
    if( (NSControlStateValueOff == event.state) &&
        (YES == [self.defaults boolForKey:PREF_DISABLE_INACTIVE]) )
    {
        //dbg msg
        os_log_debug(logHandle, "disable inactive alerts set, so ignoring inactive/off event");

        return NOTIFICATION_SKIPPED;
    }

    //no external devices mode?
    if(YES == [self.defaults boolForKey:PREF_NO_EXTERNAL_DEVICES_MODE])
    {
        //on?
        // we have the device directly
        if(NSControlStateValueOn == event.state)
        {
            //external device?
            // don't show notification
            if( (YES != [self.builtInMicID isEqualToString:deviceID]) &&
                (YES != [self.builtInCameraID isEqualToString:deviceID]) )
            {
                //dbg msg
                os_log_debug(logHandle, "ignore external devices is set, so ignoring external device 'on' event");

                return NOTIFICATION_SKIPPED;
            }
        }

        //off
        // check last device that turned off
        else
        {
            //mic
            if( (Device_Microphone == event.deviceType) &&
                (nil != self.lastMicOffID) &&
                (YES != [self.builtInMicID isEqualToString:self.lastMicOffID]) )
            {
                //dbg msg
                os_log_debug(logHandle, "ignore external devices is set, so ignoring external mic 'off' event");

                return NOTIFICATION_SKIPPED;
            }

            //camera
            if( (Device_Camera == event.deviceType) &&
                (nil != self.lastCameraOffID) &&
                (YES != [self.builtInCameraID isEqualToString:self.lastCameraOffID]) )
            {
                //dbg msg
                os_log_debug(logHandle, "ignore external devices is set, so ignoring external camera 'off' event");

                return NOTIFICATION_SKIPPED;
            }
        }
    }

    //macOS sometimes delivers 2x events for same device
    // ignore if same state as last, and < 1.0s ago
    if( (nil != lastEvent) &&
        (lastEvent.deviceType == event.deviceType) &&
        (lastEvent.state == event.state) &&
        ([event.timestamp timeIntervalSinceDate:lastEvent.timestamp] < 1.0f) )
    {
        //dbg msg
        os_log_debug(logHandle, "ignoring event as it was same state as last (%ld), and happened <1.0s ago", (long)event.state);

        return NOTIFICATION_SPURIOUS;
    }

    //client provided?
    // check if its allowed (match is simply: device and path)
    // but never match unidentified processes, as they all share the same placeholder path
    if( (nil != event.client) &&
        (YES != [event.client.path isEqualToString:UNKNOWN_ITEM]) )
    {
        for(NSDictionary* allowedItem in [self.defaults objectForKey:PREFS_ALLOWED_ITEMS])
        {
            //match?
            if( ([allowedItem[EVENT_DEVICE] intValue] == event.deviceType) &&
                (YES == [allowedItem[EVENT_PROCESS_PATH] isEqualToString:event.client.path]) )
            {
                //dbg msg
                os_log_debug(logHandle, "%{public}@ is allowed to access %d, so no notification will be shown", event.client.path, event.deviceType);

                return NOTIFICATION_SKIPPED;
            }
        }
    }

    return NOTIFICATION_DELIVER;
}

@end

//arguments for /bin/bash, to run user's action
// bash runs "$0" "$@": path and args arrive as-is, never re-parsed by the shell
// (still via bash, so scripts without a #! line run as before)
NSArray<NSString*>* userActionArguments(NSString* actionPath, BOOL passArgs, int deviceType, NSControlStateValue state, NSNumber* pid, NSUInteger activeCount)
{
    //args
    NSMutableArray* arguments = [NSMutableArray arrayWithObjects:@"-c", @"\"$0\" \"$@\"", actionPath, nil];

    //pass args?
    if(YES == passArgs)
    {
        //add device
        [arguments addObjectsFromArray:@[@"-device", (Device_Camera == deviceType) ? @"camera" : @"microphone"]];

        //add event
        [arguments addObjectsFromArray:@[@"-event", (NSControlStateValueOn == state) ? @"on" : @"off"]];

        //add process
        if(nil != pid)
        {
            [arguments addObjectsFromArray:@[@"-process", pid.stringValue]];
        }

        //add active device count
        [arguments addObjectsFromArray:@[@"-activeCount", [NSString stringWithFormat:@"%lu", (unsigned long)activeCount]]];
    }

    return arguments;
}
