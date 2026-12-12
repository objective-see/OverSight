//
//  file: EventLogicTests.m
//  project: OverSight (tests)
//  description: unit tests for Application/EventLogic.m
//

@import XCTest;

#import "consts.h"
#import "utilities.h"
#import "EventLogic.h"

#define BUILT_IN_MIC @"BuiltInMicrophoneDevice"
#define BUILT_IN_CAMERA @"FaceTimeHDCamera"
#define EXTERNAL_DEVICE @"USB-Webcam-1234"

#pragma mark - diffAttributions

@interface AttributionTests : XCTestCase
@end

@implementation AttributionTests

-(void)testNothingToCompareReturnsNil
{
    XCTAssertNil(diffAttributions(nil, @[@1]));
    XCTAssertNil(diffAttributions(@[@1], nil));
    XCTAssertNil(diffAttributions(nil, nil));
}

-(void)testSameAttributionsHaveNoChanges
{
    XCTAssertFalse(diffAttributions(@[@1, @2], @[@1, @2]).hasChanges);
    XCTAssertFalse(diffAttributions(@[], @[]).hasChanges);
}

-(void)testFirstProcessIsOn
{
    AttributionChange* change = diffAttributions(@[], @[@123]);
    XCTAssertTrue(change.hasChanges);
    XCTAssertEqual(change.state, NSControlStateValueOn);
    XCTAssertEqualObjects(change.insertedPIDs, @[@123]);
}

-(void)testLastProcessGoneIsOff
{
    AttributionChange* change = diffAttributions(@[@123], @[]);
    XCTAssertTrue(change.hasChanges);
    XCTAssertEqual(change.state, NSControlStateValueOff);
    XCTAssertEqualObjects(change.insertedPIDs, @[]);
}

-(void)testAdditionalProcessIsOnForNewProcessOnly
{
    AttributionChange* change = diffAttributions(@[@1], @[@1, @2]);
    XCTAssertEqual(change.state, NSControlStateValueOn);
    XCTAssertEqualObjects(change.insertedPIDs, @[@2]);
}

-(void)testSwappedProcessIsOnForNewProcess
{
    AttributionChange* change = diffAttributions(@[@1], @[@2]);
    XCTAssertEqual(change.state, NSControlStateValueOn);
    XCTAssertEqualObjects(change.insertedPIDs, @[@2]);
}

-(void)testInsertedPIDsKeepOrder
{
    XCTAssertEqualObjects(diffAttributions(@[], @[@3, @1, @2]).insertedPIDs, (@[@3, @1, @2]));
}

//current behavior: when one of several processes stops, an 'off' event
// is reported even though another process still uses the device
-(void)testOneOfSeveralProcessesGoneIsReportedAsOff
{
    AttributionChange* change = diffAttributions(@[@1, @2], @[@2]);
    XCTAssertTrue(change.hasChanges);
    XCTAssertEqual(change.state, NSControlStateValueOff);
}

@end

#pragma mark - NotificationFilter

@interface NotificationFilterTests : XCTestCase
@property(nonatomic, copy) NSString* suiteName;
@property(nonatomic, retain) NotificationFilter* filter;
@end

@implementation NotificationFilterTests

-(void)setUp
{
    //isolated preferences, never the real app's
    self.suiteName = [@"com.objective-see.oversight.tests." stringByAppendingString:NSUUID.UUID.UUIDString];

    self.filter = [[NotificationFilter alloc] init];
    self.filter.defaults = [[NSUserDefaults alloc] initWithSuiteName:self.suiteName];
    self.filter.builtInMicID = BUILT_IN_MIC;
    self.filter.builtInCameraID = BUILT_IN_CAMERA;
}

-(void)tearDown
{
    [self.filter.defaults removePersistentDomainForName:self.suiteName];
}

-(Event*)event:(int)deviceType state:(NSControlStateValue)state path:(NSString*)path
{
    Client* client = nil;
    if(nil != path)
    {
        client = [[Client alloc] init];
        client.pid = @42;
        client.path = path;
        client.name = path.lastPathComponent;
    }
    return [[Event alloc] init:client device:nil deviceType:deviceType state:state];
}

-(Event*)event:(int)deviceType state:(NSControlStateValue)state secondsAfter:(NSTimeInterval)seconds previous:(Event*)previous
{
    Event* event = [self event:deviceType state:state path:nil];
    event.timestamp = [previous.timestamp dateByAddingTimeInterval:seconds];
    return event;
}

-(NSInteger)decide:(Event*)event device:(NSString*)deviceID
{
    return [self.filter decisionForEvent:event deviceID:deviceID lastEvent:nil];
}

//defaults

-(void)testOnAndOffEventsAreDeliveredByDefault
{
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOn path:@"/Applications/Zoom.app"] device:BUILT_IN_CAMERA], NOTIFICATION_DELIVER);
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_DELIVER);
}

//disabled

-(void)testDisabledIgnoresEverything
{
    [self.filter.defaults setBool:YES forKey:PREF_IS_DISABLED];
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOn path:nil] device:BUILT_IN_CAMERA], NOTIFICATION_SPURIOUS);
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_SPURIOUS);
}

//inactive alerts

-(void)testDisableInactiveSkipsOffEvents
{
    [self.filter.defaults setBool:YES forKey:PREF_DISABLE_INACTIVE];
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_SKIPPED);
}

-(void)testDisableInactiveStillDeliversOnEvents
{
    [self.filter.defaults setBool:YES forKey:PREF_DISABLE_INACTIVE];
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOn path:nil] device:BUILT_IN_MIC], NOTIFICATION_DELIVER);
}

//no external devices mode

-(void)testNoExternalModeSkipsExternalDeviceOn
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOn path:nil] device:EXTERNAL_DEVICE], NOTIFICATION_SKIPPED);
}

-(void)testNoExternalModeDeliversBuiltInDevicesOn
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOn path:nil] device:BUILT_IN_CAMERA], NOTIFICATION_DELIVER);
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOn path:nil] device:BUILT_IN_MIC], NOTIFICATION_DELIVER);
}

//'on' with no device identified (e.g. headphones as input) counts as external
-(void)testNoExternalModeSkipsUnknownDeviceOn
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOn path:nil] device:nil], NOTIFICATION_SKIPPED);
}

-(void)testNoExternalModeSkipsOffWhenExternalMicTurnedOffLast
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    self.filter.lastMicOffID = EXTERNAL_DEVICE;
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_SKIPPED);
}

-(void)testNoExternalModeDeliversOffWhenBuiltInMicTurnedOffLast
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    self.filter.lastMicOffID = BUILT_IN_MIC;
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_DELIVER);
}

-(void)testNoExternalModeDeliversOffWhenNothingTurnedOffYet
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_DELIVER);
}

-(void)testNoExternalModeSkipsOffWhenExternalCameraTurnedOffLast
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    self.filter.lastCameraOffID = EXTERNAL_DEVICE;
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_SKIPPED);
}

-(void)testNoExternalModeCameraOffIgnoresLastMicOff
{
    [self.filter.defaults setBool:YES forKey:PREF_NO_EXTERNAL_DEVICES_MODE];
    self.filter.lastMicOffID = EXTERNAL_DEVICE;
    self.filter.lastCameraOffID = BUILT_IN_CAMERA;
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_DELIVER);
}

//duplicate events

-(void)testRepeatOfSameStateWithinOneSecondIsSpurious
{
    Event* first = [self event:Device_Camera state:NSControlStateValueOn path:nil];
    Event* second = [self event:Device_Camera state:NSControlStateValueOn secondsAfter:0.5 previous:first];
    XCTAssertEqual([self.filter decisionForEvent:second deviceID:BUILT_IN_CAMERA lastEvent:first], NOTIFICATION_SPURIOUS);
}

-(void)testRepeatOfSameStateAfterOneSecondIsDelivered
{
    Event* first = [self event:Device_Camera state:NSControlStateValueOn path:nil];
    Event* second = [self event:Device_Camera state:NSControlStateValueOn secondsAfter:1.5 previous:first];
    XCTAssertEqual([self.filter decisionForEvent:second deviceID:BUILT_IN_CAMERA lastEvent:first], NOTIFICATION_DELIVER);
}

-(void)testQuickStateChangeIsDelivered
{
    Event* on = [self event:Device_Microphone state:NSControlStateValueOn path:nil];
    Event* off = [self event:Device_Microphone state:NSControlStateValueOff secondsAfter:0.2 previous:on];
    XCTAssertEqual([self.filter decisionForEvent:off deviceID:nil lastEvent:on], NOTIFICATION_DELIVER);
}

-(void)testSameStateOnOtherDeviceTypeIsDelivered
{
    Event* mic = [self event:Device_Microphone state:NSControlStateValueOn path:nil];
    Event* camera = [self event:Device_Camera state:NSControlStateValueOn secondsAfter:0.2 previous:mic];
    XCTAssertEqual([self.filter decisionForEvent:camera deviceID:BUILT_IN_CAMERA lastEvent:mic], NOTIFICATION_DELIVER);
}

//camera is device type 0, so a missing last event must not look like a camera event
-(void)testFirstCameraOffEventIsDelivered
{
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_DELIVER);
}

//allowed items

-(void)allow:(NSString*)path device:(int)deviceType
{
    [self.filter.defaults setObject:@[@{EVENT_DEVICE: @(deviceType), EVENT_PROCESS_PATH: path}] forKey:PREFS_ALLOWED_ITEMS];
}

-(void)testAllowedProcessIsSkipped
{
    [self allow:@"/Applications/zoom.us.app" device:Device_Camera];
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOn path:@"/Applications/zoom.us.app"] device:BUILT_IN_CAMERA], NOTIFICATION_SKIPPED);
}

-(void)testAllowedProcessOnOtherDeviceIsDelivered
{
    [self allow:@"/Applications/zoom.us.app" device:Device_Camera];
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOn path:@"/Applications/zoom.us.app"] device:BUILT_IN_MIC], NOTIFICATION_DELIVER);
}

-(void)testOtherProcessIsDelivered
{
    [self allow:@"/Applications/zoom.us.app" device:Device_Camera];
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOn path:@"/tmp/zoom.us.app"] device:BUILT_IN_CAMERA], NOTIFICATION_DELIVER);
}

-(void)testEventWithoutProcessIgnoresAllowedItems
{
    [self allow:@"/Applications/zoom.us.app" device:Device_Camera];
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOff path:nil] device:nil], NOTIFICATION_DELIVER);
}

//path of a process that exited before it could be looked up
// resolved the same way AVMonitor does
-(NSString*)pathOfExitedProcess
{
    NSTask* task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/true"];
    XCTAssertTrue([task launchAndReturnError:nil]);
    [task waitUntilExit];

    XCTAssertNil(getProcessPath(task.processIdentifier));
    return valueForStringItem(getProcessPath(task.processIdentifier));
}

//all unidentified processes share the same placeholder path
// so a rule for one must not silence alerts for the others
-(void)testAllowingUnidentifiedProcessDoesNotAllowOthers
{
    //user clicked 'Allow (always)' on an unidentified process
    [self allow:[self pathOfExitedProcess] device:Device_Camera];

    //a different process, also gone before lookup
    XCTAssertEqual([self decide:[self event:Device_Camera state:NSControlStateValueOn path:[self pathOfExitedProcess]] device:BUILT_IN_CAMERA], NOTIFICATION_DELIVER);
}

-(void)testAllowingUnidentifiedProcessDoesNotAllowOthersOnMic
{
    [self allow:[self pathOfExitedProcess] device:Device_Microphone];
    XCTAssertEqual([self decide:[self event:Device_Microphone state:NSControlStateValueOn path:[self pathOfExitedProcess]] device:BUILT_IN_MIC], NOTIFICATION_DELIVER);
}

@end

#pragma mark - userActionArguments

@interface UserActionTests : XCTestCase
@property(nonatomic, copy) NSString* tempDir;
@property(nonatomic, copy) NSString* previousDir;
@end

@implementation UserActionTests

-(void)setUp
{
    self.tempDir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:self.tempDir withIntermediateDirectories:YES attributes:nil error:nil]);

    //run from the scratch directory, so any injected relative 'touch' would land here
    self.previousDir = NSFileManager.defaultManager.currentDirectoryPath;
    [NSFileManager.defaultManager changeCurrentDirectoryPath:self.tempDir];
}

-(void)tearDown
{
    [NSFileManager.defaultManager changeCurrentDirectoryPath:self.previousDir];
    [NSFileManager.defaultManager removeItemAtPath:self.tempDir error:nil];
}

//write an executable script that prints its arguments, one per line
-(NSString*)scriptNamed:(NSString*)name shebang:(BOOL)shebang
{
    NSString* path = [self.tempDir stringByAppendingPathComponent:name];
    NSString* body = [NSString stringWithFormat:@"%@for arg in \"$@\"; do echo \"$arg\"; done\n", shebang ? @"#!/bin/sh\n" : @""];
    XCTAssertTrue([body writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    XCTAssertTrue(setFilePermissions(path, 0755, NO));
    return path;
}

-(NSString*)run:(NSArray*)arguments
{
    NSDictionary* results = execTask(SHELL, arguments, YES, YES);
    XCTAssertEqualObjects(results[EXIT_CODE], @0, @"stderr: %@", [[NSString alloc] initWithData:results[STDERR] encoding:NSUTF8StringEncoding]);
    return [[NSString alloc] initWithData:results[STDOUT] encoding:NSUTF8StringEncoding] ?: @"";
}

-(void)testWithoutArgsOnlyPathIsPassed
{
    XCTAssertEqualObjects(userActionArguments(@"/x/action.sh", NO, Device_Camera, NSControlStateValueOn, @42, 1),
                          (@[@"-c", @"\"$0\" \"$@\"", @"/x/action.sh"]));
}

-(void)testArgsForCameraOn
{
    XCTAssertEqualObjects(userActionArguments(@"/x/action.sh", YES, Device_Camera, NSControlStateValueOn, @42, 1),
                          (@[@"-c", @"\"$0\" \"$@\"", @"/x/action.sh",
                             @"-device", @"camera", @"-event", @"on", @"-process", @"42", @"-activeCount", @"1"]));
}

-(void)testArgsForMicOffWithoutProcess
{
    XCTAssertEqualObjects(userActionArguments(@"/x/action.sh", YES, Device_Microphone, NSControlStateValueOff, nil, 0),
                          (@[@"-c", @"\"$0\" \"$@\"", @"/x/action.sh",
                             @"-device", @"microphone", @"-event", @"off", @"-activeCount", @"0"]));
}

-(void)testScriptReceivesArgsAsSeparateWords
{
    NSString* script = [self scriptNamed:@"action.sh" shebang:YES];
    XCTAssertEqualObjects([self run:userActionArguments(script, YES, Device_Camera, NSControlStateValueOn, @42, 2)],
                          @"-device\ncamera\n-event\non\n-process\n42\n-activeCount\n2\n");
}

-(void)testScriptPathWithSpacesRuns
{
    NSString* script = [self scriptNamed:@"my action script.sh" shebang:YES];
    XCTAssertEqualObjects([self run:userActionArguments(script, YES, Device_Microphone, NSControlStateValueOff, nil, 0)],
                          @"-device\nmicrophone\n-event\noff\n-activeCount\n0\n");
}

//scripts without a #! line ran before (via bash), so must still run
-(void)testScriptWithoutShebangRuns
{
    NSString* script = [self scriptNamed:@"no-shebang.sh" shebang:NO];
    XCTAssertEqualObjects([self run:userActionArguments(script, YES, Device_Camera, NSControlStateValueOff, nil, 0)],
                          @"-device\ncamera\n-event\noff\n-activeCount\n0\n");
}

//shell syntax in the script's file name must not run
// (old code wrapped the path in double quotes, which still expand $(...) and `...`)
-(void)testShellSyntaxInScriptNameIsNotExecuted
{
    NSString* script = [self scriptNamed:@"evil $(touch pwned-dollar) `touch pwned-backtick`.sh" shebang:YES];

    XCTAssertEqualObjects([self run:userActionArguments(script, NO, Device_Camera, NSControlStateValueOn, nil, 0)], @"");

    XCTAssertFalse([NSFileManager.defaultManager fileExistsAtPath:[self.tempDir stringByAppendingPathComponent:@"pwned-dollar"]]);
    XCTAssertFalse([NSFileManager.defaultManager fileExistsAtPath:[self.tempDir stringByAppendingPathComponent:@"pwned-backtick"]]);
}

@end
