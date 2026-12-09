//
//  SQRLTerminationListener.m
//  Squirrel
//
//  Created by Justin Spahr-Summers on 2013-10-04.
//  Copyright (c) 2013 GitHub. All rights reserved.
//

#import "SQRLTerminationListener.h"

#import <ReactiveObjC/NSArray+RACSequenceAdditions.h>
#import <ReactiveObjC/RACDisposable.h>
#import <ReactiveObjC/RACScheduler.h>
#import <ReactiveObjC/RACSequence.h>
#import <ReactiveObjC/RACSignal+Operations.h>
#import <ReactiveObjC/RACSubscriber.h>

#import <libproc.h>
#import <sys/errno.h>
#import <sys/signal.h>

@interface SQRLTerminationListener ()

@property (nonatomic, copy, readonly) NSURL *bundleURL;
@property (nonatomic, copy, readonly) NSString *bundleIdentifier;
@property (nonatomic, assign, readonly) pid_t processIdentifier;

// Waits for the process identified by the given PID to terminate.
//
// Returns a signal which sends `processIdentifier` as soon as the process is
// being monitored, then completes once it exits, all on a background thread.
- (RACSignal *)waitForTerminationOfProcessIdentifier:(pid_t)processIdentifier;

// Whether the process identified by the given PID is alive and running an
// executable inside `bundleURL`. Guards against a reused pid after the
// requesting application has already quit.
- (BOOL)processIdentifier:(pid_t)processIdentifier isRunningFromBundleURL:(NSURL *)bundleURL;

@end

@implementation SQRLTerminationListener

#pragma mark Lifecycle

- (id)initWithURL:(NSURL *)bundleURL bundleIdentifier:(NSString *)bundleID {
	NSParameterAssert(bundleID != nil);

	return [self initWithURL:bundleURL bundleIdentifier:bundleID processIdentifier:0];
}

- (id)initWithURL:(NSURL *)bundleURL bundleIdentifier:(NSString *)bundleID processIdentifier:(pid_t)processIdentifier {
	NSParameterAssert(bundleURL != nil);

	self = [super init];
	if (self == nil) return nil;

	_bundleURL = bundleURL.URLByStandardizingPath;
	_bundleIdentifier = [bundleID copy];
	_processIdentifier = processIdentifier;

	return self;
}

#pragma mark Termination Listening

- (RACSignal *)waitForTermination {
	RACSignal *launchServicesInstances = [[[RACSignal
		defer:^{
			if (self.bundleIdentifier == nil) return [RACSignal empty];

			NSArray *apps = [NSRunningApplication runningApplicationsWithBundleIdentifier:self.bundleIdentifier];
			return [apps.rac_sequence signalWithScheduler:RACScheduler.immediateScheduler];
		}]
		filter:^(NSRunningApplication *application) {
			return [application.bundleURL.URLByStandardizingPath isEqual:self.bundleURL];
		}]
		flattenMap:^(NSRunningApplication *application) {
			return [[self
				waitForTerminationOfProcessIdentifier:application.processIdentifier]
				mapReplace:application];
		}];

	// When Launch Services already lists the requesting process, the two waits
	// share one pid and complete together; this only adds anything when it
	// cannot see it.
	RACSignal *requestingInstance = [RACSignal
		defer:^{
			pid_t pid = self.processIdentifier;
			if (pid <= 0) return [RACSignal empty];

			NSArray *apps = (self.bundleIdentifier != nil ? [NSRunningApplication runningApplicationsWithBundleIdentifier:self.bundleIdentifier] : @[]);
			for (NSRunningApplication *application in apps) {
				if (application.processIdentifier == pid) return [RACSignal empty];
			}

			if (![self processIdentifier:pid isRunningFromBundleURL:self.bundleURL]) return [RACSignal empty];

			return [[self
				waitForTerminationOfProcessIdentifier:pid]
				mapReplace:@(pid)];
		}];

	return [[RACSignal
		merge:@[ launchServicesInstances, requestingInstance ]]
		setNameWithFormat:@"%@ -waitForTermination", self];
}

- (BOOL)processIdentifier:(pid_t)processIdentifier isRunningFromBundleURL:(NSURL *)bundleURL {
	char pathBuffer[PROC_PIDPATHINFO_MAXSIZE];
	int length = proc_pidpath(processIdentifier, pathBuffer, sizeof(pathBuffer));
	if (length <= 0) return NO;

	NSString *executablePath = [[NSString stringWithUTF8String:pathBuffer] stringByResolvingSymlinksInPath];
	NSString *bundlePath = [bundleURL.URLByResolvingSymlinksInPath.path stringByAppendingString:@"/"];
	return [executablePath hasPrefix:bundlePath];
}

- (RACSignal *)waitForTerminationOfProcessIdentifier:(pid_t)processIdentifier {
	return [[RACSignal
		createSignal:^(id<RACSubscriber> subscriber) {
			dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, processIdentifier, DISPATCH_PROC_EXIT, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0));

			dispatch_source_set_registration_handler(source, ^{
				[subscriber sendNext:@(processIdentifier)];

				// A process that exited between the liveness check and the
				// registration never fires the exit event; check once more
				// now that the source is armed.
				if (kill(processIdentifier, 0) != 0 && errno == ESRCH) {
					[subscriber sendCompleted];
				}
			});

			dispatch_source_set_event_handler(source, ^{
				[subscriber sendCompleted];
			});

			dispatch_resume(source);
			return [RACDisposable disposableWithBlock:^{
				dispatch_source_cancel(source);
			}];
		}]
		setNameWithFormat:@"%@ -waitForTerminationOfProcessIdentifier: %i", self, (int)processIdentifier];
}

#pragma mark NSObject

- (NSString *)description {
	return [NSString stringWithFormat:@"<%@: %p>{ bundleURL: %@, bundleIdentifier: %@, processIdentifier: %i }", self.class, self, self.bundleURL, self.bundleIdentifier, (int)self.processIdentifier];
}

@end
