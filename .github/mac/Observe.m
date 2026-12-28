// Smoke test for the normal macOS update handoff on disposable CI runners.
// Only observe the exact app in this test's verified, content-addressed cache.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void spin(void){
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.2]];
}
int main(int argc, char **argv){
    @autoreleasepool {
        if(argc!=4||!getenv("GITHUB_ACTIONS")||!getenv("RUNNER_TEMP"))return 2;
        NSString *temp=[[NSString stringWithUTF8String:getenv("RUNNER_TEMP")] stringByResolvingSymlinksInPath];
        NSString *exe=[[NSString stringWithUTF8String:argv[1]] stringByResolvingSymlinksInPath];
        NSString *target=[[NSString stringWithUTF8String:argv[2]] stringByStandardizingPath];
        NSString *cache=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Laron Games/Updates/"];
        if(![exe hasPrefix:[temp stringByAppendingString:@"/"]]||![exe hasSuffix:@"/Laron Games.app/Contents/MacOS/LaronGames"])return 3;
        if(![target hasPrefix:cache]||![target.lastPathComponent isEqualToString:@"Laron Games.app"])return 4;
        BOOL offline=strcmp(argv[3],"offline")==0;
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        NSTask *task=[NSTask new];
        task.executableURL=[NSURL fileURLWithPath:exe];
        task.arguments=offline?@[@"--offline"]:@[];
        NSError *error=nil;
        if(![task launchAndReturnError:&error]){fprintf(stderr,"%s\n",error.description.UTF8String);return 5;}
        NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:offline?80:320];
        NSRunningApplication *found=nil;
        while(deadline.timeIntervalSinceNow>0){
            @autoreleasepool {
                spin();
                if(![[NSFileManager defaultManager] fileExistsAtPath:target])continue;
                NSArray<NSRunningApplication*> *apps=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.loru77.larongames"];
                for(NSRunningApplication *item in apps){
                    if(item.finishedLaunching && !item.terminated &&
                       [item.bundleURL.path.stringByResolvingSymlinksInPath isEqualToString:target.stringByResolvingSymlinksInPath]){
                        found=item;break;
                    }
                }
                if(found&&!task.running)break;
            }
        }
        if(!found||found.terminated||task.running||task.terminationStatus!=0)return 6;
        if(![found terminate])return 7;
        deadline=[NSDate dateWithTimeIntervalSinceNow:20];
        while(!found.terminated&&deadline.timeIntervalSinceNow>0)spin();
        if(!found.terminated)return 8;
        printf("PASS previous published launcher opened verified update %s\n",argv[3]);
        return 0;
    }
}
