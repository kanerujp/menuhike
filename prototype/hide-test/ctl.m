// Own minimal test. Holds the allow-list for 15 s, then releases it. Exiting also releases it.
#import <AppKit/AppKit.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <ApplicationServices/ApplicationServices.h>
int main(void){@autoreleasepool{
 printf("accessibility trusted: %d\n",AXIsProcessTrusted());
 if(!dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore",RTLD_NOW)){puts("no framework");return 1;}
 Class C=NSClassFromString(@"MBAssessmentModeConfiguration"),A=NSClassFromString(@"MBAssessmentModeAssertion");
 SEL ci=NSSelectorFromString(@"initWithAllowedSystemItems:allowedBundleIdentifiers:"),ac=NSSelectorFromString(@"activateWithConfiguration:completionHandler:"),iv=NSSelectorFromString(@"invalidate");
 if(![C instancesRespondToSelector:ci]||![A instancesRespondToSelector:ac]||![A instancesRespondToSelector:iv]){puts("API changed");return 1;}
 NSMutableArray*sys=[NSMutableArray array];for(int i=0;i<64;i++)[sys addObject:@(i)];
 NSMutableSet*b=[NSMutableSet set];for(NSRunningApplication*r in NSWorkspace.sharedWorkspace.runningApplications)if(r.bundleIdentifier&&![r.bundleIdentifier isEqual:@"test.menuhike.MHHide"])[b addObject:r.bundleIdentifier];
 printf("allowed apps: %lu\n",(unsigned long)b.count);
 if(getenv("DRY")){puts("dry run only");return 0;}
 id c=((id(*)(id,SEL,id,id))objc_msgSend)([C alloc],ci,sys,b.allObjects);id as=[[A alloc] init];
 ((void(*)(id,SEL,id,void(^)(NSError*)))objc_msgSend)(as,ac,c,^(NSError*e){printf("activate: %s\n",e?e.description.UTF8String:"OK");fflush(stdout);});
 [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:15]];
 ((void(*)(id,SEL))objc_msgSend)(as,iv);puts("released");
 [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];}return 0;}
