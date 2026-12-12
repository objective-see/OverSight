//
//  file: UtilitiesTests.m
//  project: OverSight (tests)
//  description: unit tests for Shared/Utilities.m
//
//  tests run without a host app, so OverSight's camera/mic
//  monitoring is never started while testing
//

@import OSLog;
@import XCTest;

#import "consts.h"
#import "utilities.h"

#import <unistd.h>

//log handle
// normally defined in the app's main.m
os_log_t logHandle = nil;

//an app that ships with every macOS install
#define SYSTEM_APP @"/System/Applications/Calculator.app"

@interface UtilitiesTests : XCTestCase

//per-test scratch directory
@property(nonatomic, copy) NSString* tempDir;

@end

@implementation UtilitiesTests

+(void)setUp
{
    logHandle = os_log_create("com.objective-see.oversight.tests", "tests");
}

-(void)setUp
{
    self.tempDir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:self.tempDir withIntermediateDirectories:YES attributes:nil error:nil]);
}

-(void)tearDown
{
    [NSFileManager.defaultManager removeItemAtPath:self.tempDir error:nil];
}

//write string to a file in the scratch directory
-(NSString*)writeFile:(NSString*)name contents:(NSString*)contents
{
    NSString* path = [self.tempDir stringByAppendingPathComponent:name];
    XCTAssertTrue([contents writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    return path;
}

//path of the test runner's own executable
-(NSString*)selfPath
{
    NSString* path = getProcessPath(getpid());
    XCTAssertNotNil(path);
    return path;
}

#pragma mark - topLevelApp

-(void)testTopLevelAppReturnsBundleForBinaryInsideApp
{
    XCTAssertEqualObjects(topLevelApp(@"/Applications/Foo.app/Contents/MacOS/Foo"), @"/Applications/Foo.app");
}

-(void)testTopLevelAppReturnsOutermostAppForNestedHelper
{
    XCTAssertEqualObjects(topLevelApp(@"/Applications/Foo.app/Contents/Helpers/Bar.app/Contents/MacOS/Bar"), @"/Applications/Foo.app");
}

-(void)testTopLevelAppIsCaseInsensitive
{
    XCTAssertEqualObjects(topLevelApp(@"/Applications/Foo.APP/Contents/MacOS/Foo"), @"/Applications/Foo.APP");
}

-(void)testTopLevelAppReturnsNilOutsideApp
{
    XCTAssertNil(topLevelApp(@"/usr/bin/true"));
    XCTAssertNil(topLevelApp(@"/Applications/Foo.app"));
}

#pragma mark - app bundle helpers

-(void)testGetAppBinaryReturnsMainExecutable
{
    NSString* binary = getAppBinary(SYSTEM_APP);
    XCTAssertEqualObjects(binary, [NSBundle bundleWithPath:SYSTEM_APP].executablePath);
    XCTAssertTrue([NSFileManager.defaultManager isExecutableFileAtPath:binary]);
}

-(void)testGetAppBinaryReturnsNilForMissingApp
{
    XCTAssertNil(getAppBinary([self.tempDir stringByAppendingPathComponent:@"Missing.app"]));
}

-(void)testGetAppBundleFindsBundleFromMainExecutable
{
    NSBundle* bundle = getAppBundle(getAppBinary(SYSTEM_APP));
    XCTAssertEqualObjects(bundle.bundlePath, SYSTEM_APP);
}

-(void)testGetAppBundleRejectsBinaryThatIsNotMainExecutable
{
    XCTAssertNil(getAppBundle([SYSTEM_APP stringByAppendingPathComponent:@"Contents/MacOS/NotTheMainBinary"]));
}

-(void)testGetAppBundleReturnsNilForStandaloneBinary
{
    XCTAssertNil(getAppBundle(@"/usr/bin/true"));
}

-(void)testFindAppBundleFindsBundleFromMainExecutable
{
    NSBundle* bundle = findAppBundle(getAppBinary(SYSTEM_APP));
    XCTAssertEqualObjects(bundle.bundlePath, SYSTEM_APP);
}

-(void)testFindAppBundleReturnsNilForStandaloneBinary
{
    XCTAssertNil(findAppBundle(@"/usr/bin/true"));
}

#pragma mark - names

-(void)testGetBinaryNameUsesBundleNameForApps
{
    NSString* expected = [NSBundle bundleWithPath:SYSTEM_APP].infoDictionary[@"CFBundleName"];
    XCTAssertNotNil(expected);
    XCTAssertEqualObjects(getBinaryName(getAppBinary(SYSTEM_APP)), expected);
}

-(void)testGetBinaryNameFallsBackToFileName
{
    XCTAssertEqualObjects(getBinaryName(@"/usr/bin/true"), @"true");
}

-(void)testGetProcessNameUsesBundleNameForApps
{
    NSString* expected = [NSBundle bundleWithPath:SYSTEM_APP].infoDictionary[@"CFBundleName"];
    XCTAssertEqualObjects(getProcessName(getAppBinary(SYSTEM_APP)), expected);
}

-(void)testGetProcessNameFallsBackToFileName
{
    XCTAssertEqualObjects(getProcessName(@"/usr/bin/true"), @"true");
}

-(void)testValueForStringItem
{
    XCTAssertEqualObjects(valueForStringItem(nil), @"unknown");
    XCTAssertEqualObjects(valueForStringItem(@"camera"), @"camera");
}

#pragma mark - hashFile

-(void)testHashFileReturnsUppercaseSHA256
{
    NSString* path = [self writeFile:@"abc.txt" contents:@"abc"];
    XCTAssertEqualObjects(hashFile(path), @"BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD");
}

-(void)testHashFileOfEmptyFile
{
    NSString* path = [self writeFile:@"empty.txt" contents:@""];
    XCTAssertEqualObjects(hashFile(path), @"E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855");
}

-(void)testHashFileOfMissingFileReturnsEmptyString
{
    NSString* hash = hashFile([self.tempDir stringByAppendingPathComponent:@"missing"]);
    XCTAssertNotNil(hash);
    XCTAssertEqual(hash.length, 0u);
}

#pragma mark - execTask

-(void)testExecTaskCapturesStdoutAndExitCode
{
    NSDictionary* results = execTask(@"/bin/echo", @[@"hello"], YES, YES);
    XCTAssertEqualObjects(results[EXIT_CODE], @0);
    XCTAssertEqualObjects([[NSString alloc] initWithData:results[STDOUT] encoding:NSUTF8StringEncoding], @"hello\n");
    XCTAssertNil(results[STDERR]);
}

-(void)testExecTaskCapturesStderrAndNonZeroExitCode
{
    NSDictionary* results = execTask(@"/bin/sh", @[@"-c", @"echo oops 1>&2; exit 3"], YES, YES);
    XCTAssertEqualObjects(results[EXIT_CODE], @3);
    XCTAssertEqualObjects([[NSString alloc] initWithData:results[STDERR] encoding:NSUTF8StringEncoding], @"oops\n");
    XCTAssertNil(results[STDOUT]);
}

-(void)testExecTaskWaitWithoutOutputReturnsOnlyExitCode
{
    NSDictionary* results = execTask(@"/usr/bin/false", nil, YES, NO);
    XCTAssertEqualObjects(results[EXIT_CODE], @1);
    XCTAssertNil(results[STDOUT]);
}

-(void)testExecTaskWithoutWaitingReturnsNoExitCode
{
    NSDictionary* results = execTask(@"/usr/bin/true", nil, NO, NO);
    XCTAssertNotNil(results);
    XCTAssertNil(results[EXIT_CODE]);
}

-(void)testExecTaskWithMissingBinaryReturnsEmptyResults
{
    NSDictionary* results = execTask([self.tempDir stringByAppendingPathComponent:@"missing"], @[], YES, YES);
    XCTAssertNotNil(results);
    XCTAssertEqual(results.count, 0u);
}

//arguments go straight to the binary, never through a shell
// so shell syntax in them must arrive unchanged
-(void)testExecTaskDoesNotInterpretShellSyntaxInArguments
{
    NSArray* hostile = @[@"$(id)", @"`whoami`", @"; touch /tmp/pwned", @"| cat", @"$HOME"];
    NSDictionary* results = execTask(@"/bin/echo", hostile, YES, YES);
    XCTAssertEqualObjects(results[EXIT_CODE], @0);
    XCTAssertEqualObjects([[NSString alloc] initWithData:results[STDOUT] encoding:NSUTF8StringEncoding],
                          [[hostile componentsJoinedByString:@" "] stringByAppendingString:@"\n"]);
}

//a child that fills the stderr pipe (64KB buffer) before writing stdout
// must not deadlock: both pipes have to be drained at the same time
-(void)testExecTaskDoesNotDeadlockOnLargeStderr
{
    XCTestExpectation* finished = [self expectationWithDescription:@"execTask returned"];
    __block NSDictionary* results = nil;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        results = execTask(@"/bin/sh", @[@"-c", @"head -c 262144 /dev/zero 1>&2; echo done"], YES, YES);
        [finished fulfill];
    });

    [self waitForExpectations:@[finished] timeout:10];

    XCTAssertEqualObjects(results[EXIT_CODE], @0);
    XCTAssertEqual([results[STDERR] length], 262144u);
    XCTAssertEqualObjects([[NSString alloc] initWithData:results[STDOUT] encoding:NSUTF8StringEncoding], @"done\n");
}

#pragma mark - processes

-(void)testGetProcessPathOfSelf
{
    NSString* path = [self selfPath];
    XCTAssertTrue([NSFileManager.defaultManager isExecutableFileAtPath:path]);
    XCTAssertEqualObjects(path.lastPathComponent, NSProcessInfo.processInfo.processName);
}

-(void)testIsProcessAliveForSelfAndLaunchd
{
    XCTAssertTrue(isProcessAlive(getpid()));

    //owned by root: kill() fails with EPERM, which still means alive
    XCTAssertTrue(isProcessAlive(1));
}

-(void)testIsProcessAliveIsFalseAfterProcessExits
{
    NSTask* task = [NSTask launchedTaskWithLaunchPath:@"/usr/bin/true" arguments:@[]];
    [task waitUntilExit];
    XCTAssertFalse(isProcessAlive(task.processIdentifier));
}

-(void)testFindProcessFindsRunningProcessByPath
{
    pid_t pid = findProcess([self selfPath]);
    XCTAssertNotEqual(pid, 0);
    XCTAssertEqualObjects(getProcessPath(pid), [self selfPath]);
}

-(void)testFindProcessReturnsZeroForUnknownPath
{
    XCTAssertEqual(findProcess([self.tempDir stringByAppendingPathComponent:@"not-running"]), 0);
}

-(void)testGetProcessIDsIncludesSelf
{
    NSNumber* me = @(getpid());
    XCTAssertTrue([getProcessIDs([self selfPath], -1) containsObject:me]);
    XCTAssertTrue([getProcessIDs([self selfPath], (int)getuid()) containsObject:me]);
}

-(void)testGetProcessIDsFiltersByUser
{
    uid_t otherUser = (0 == getuid()) ? 501 : 0;
    XCTAssertFalse([getProcessIDs([self selfPath], (int)otherUser) containsObject:@(getpid())]);
}

#pragma mark - setFilePermissions

-(void)testSetFilePermissionsOnFile
{
    NSString* path = [self writeFile:@"file.txt" contents:@"x"];
    XCTAssertTrue(setFilePermissions(path, 0600, NO));
    NSDictionary* attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    XCTAssertEqual([attributes[NSFilePosixPermissions] shortValue], 0600);
}

-(void)testSetFilePermissionsRecursively
{
    NSString* dir = [self.tempDir stringByAppendingPathComponent:@"dir"];
    XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:nil]);
    NSString* nested = [dir stringByAppendingPathComponent:@"nested.txt"];
    XCTAssertTrue([@"x" writeToFile:nested atomically:YES encoding:NSUTF8StringEncoding error:nil]);

    XCTAssertTrue(setFilePermissions(dir, 0700, YES));

    for(NSString* path in @[dir, nested])
    {
        NSDictionary* attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
        XCTAssertEqual([attributes[NSFilePosixPermissions] shortValue], 0700, @"%@", path);
    }
}

-(void)testSetFilePermissionsFailsForMissingFile
{
    XCTAssertFalse(setFilePermissions([self.tempDir stringByAppendingPathComponent:@"missing"], 0600, NO));
}

#pragma mark - hasRequiredCodeSigningFlags
//the root helper only talks to clients that pass this check

-(void)testCodeSigningFlagsRequireValidAndRuntime
{
    XCTAssertTrue(hasRequiredCodeSigningFlags(CS_VALID | CS_RUNTIME));
    XCTAssertTrue(hasRequiredCodeSigningFlags(CS_VALID | CS_RUNTIME | CS_ADHOC));
}

-(void)testCodeSigningFlagsRejectValidWithoutRuntime
{
    //this case was accepted when the check used && instead of ||
    XCTAssertFalse(hasRequiredCodeSigningFlags(CS_VALID));
}

-(void)testCodeSigningFlagsRejectRuntimeWithoutValid
{
    XCTAssertFalse(hasRequiredCodeSigningFlags(CS_RUNTIME));
}

-(void)testCodeSigningFlagsRejectNone
{
    XCTAssertFalse(hasRequiredCodeSigningFlags(0));
    XCTAssertFalse(hasRequiredCodeSigningFlags(CS_ADHOC));
}

#pragma mark - verifyApp
//the root helper runs configure.sh only from bundles that pass verifyApp
// so it must reject anything not signed by the given authority

//build a minimal app bundle with the installer's bundle id, ad-hoc signed
-(NSString*)makeAdHocSignedInstallerBundle
{
    NSString* app = [self.tempDir stringByAppendingPathComponent:@"Fake Installer.app"];
    NSString* macOS = [app stringByAppendingPathComponent:@"Contents/MacOS"];
    XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:macOS withIntermediateDirectories:YES attributes:nil error:nil]);
    XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:@"/usr/bin/true" toPath:[macOS stringByAppendingPathComponent:@"installer"] error:nil]);

    NSDictionary* info = @{@"CFBundleIdentifier": INSTALLER_ID,
                           @"CFBundleExecutable": @"installer",
                           @"CFBundlePackageType": @"APPL",
                           @"CFBundleShortVersionString": @"9.9.9"};
    XCTAssertTrue([info writeToURL:[NSURL fileURLWithPath:[app stringByAppendingPathComponent:@"Contents/Info.plist"]] error:nil]);

    NSDictionary* results = execTask(@"/usr/bin/codesign", @[@"--force", @"--sign", @"-", @"--identifier", INSTALLER_ID, app], YES, YES);
    XCTAssertEqualObjects(results[EXIT_CODE], @0, @"codesign failed: %@", [[NSString alloc] initWithData:results[STDERR] encoding:NSUTF8StringEncoding]);

    return app;
}

-(void)testVerifyAppRejectsMissingPath
{
    XCTAssertNotEqual(verifyApp([self.tempDir stringByAppendingPathComponent:@"Missing.app"], @"Developer ID Application: Objective-See, LLC (VBG97UB4TA)"), noErr);
}

-(void)testVerifyAppRejectsAppleSignedAppWithWrongIdentity
{
    XCTAssertNotEqual(verifyApp(SYSTEM_APP, @"Developer ID Application: Objective-See, LLC (VBG97UB4TA)"), noErr);
}

-(void)testVerifyAppRejectsAdHocSignedBundleWithInstallerIdentifier
{
    NSString* app = [self makeAdHocSignedInstallerBundle];

    //sanity check: the signature itself is valid...
    XCTAssertEqualObjects(execTask(@"/usr/bin/codesign", @[@"--verify", app], YES, NO)[EXIT_CODE], @0);

    //...but it isn't from Objective-See (or anyone Apple vouches for)
    XCTAssertNotEqual(verifyApp(app, @"Developer ID Application: Objective-See, LLC (VBG97UB4TA)"), noErr);
}

-(void)testVerifyAppRejectsUnsignedBundle
{
    NSString* app = [self makeAdHocSignedInstallerBundle];
    XCTAssertEqualObjects(execTask(@"/usr/bin/codesign", @[@"--remove-signature", app], YES, NO)[EXIT_CODE], @0);

    XCTAssertNotEqual(verifyApp(app, @"Developer ID Application: Objective-See, LLC (VBG97UB4TA)"), noErr);
}

@end
