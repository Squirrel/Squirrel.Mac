//
//  SQRLTerminationListenerSpec.m
//  Squirrel
//
//  Created by Justin Spahr-Summers on 2013-10-07.
//  Copyright (c) 2013 GitHub. All rights reserved.
//

#import <Nimble/Nimble.h>
#import <Quick/Quick.h>
#import <ReactiveObjC/ReactiveObjC.h>
#import <Squirrel/Squirrel.h>

#import "SQRLTerminationListener.h"

#import "QuickSpec+SQRLFixtures.h"

QuickSpecBegin(SQRLTerminationListenerSpec)

__block SQRLTerminationListener *listener;

beforeEach(^{
	listener = [[SQRLTerminationListener alloc] initWithURL:self.testApplicationURL bundleIdentifier:self.testApplicationBundle.bundleIdentifier];
	expect(listener).notTo(beNil());
});

it(@"should complete immediately when the app is not running", ^{
	__block BOOL completed = NO;
	[[listener waitForTermination] subscribeCompleted:^{
		completed = YES;
	}];

	expect(@(completed)).to(beTruthy());
});

it(@"should wait until one instance terminates", ^{
	SKIP_IF_RUNNING_ON_TRAVIS

	NSRunningApplication *app = [self launchTestApplicationWithEnvironment:nil];

	__block NSRunningApplication *observedApp = nil;
	__block BOOL completed = NO;
	[[listener waitForTermination] subscribeNext:^(id x) {
		observedApp = x;
	} completed:^{
		completed = YES;
	}];

	expect(observedApp).toEventually(equal(app));
	expect(@(completed)).to(beFalsy());

	[app forceTerminate];
	expect(@(app.terminated)).toEventually(beTruthy());
	expect(@(completed)).toEventually(beTruthy());
});

it(@"should wait until multiple instances terminate", ^{
	SKIP_IF_RUNNING_ON_TRAVIS

	NSRunningApplication *app1 = [self launchTestApplicationWithEnvironment:nil];
	NSRunningApplication *app2 = [self launchTestApplicationWithEnvironment:nil];

	__block BOOL completed = NO;
	[[listener waitForTermination] subscribeCompleted:^{
		completed = YES;
	}];

	expect(@(completed)).to(beFalsy());

	[app1 forceTerminate];
	expect(@(app1.terminated)).toEventually(beTruthy());
	expect(@(completed)).to(beFalsy());

	[app2 forceTerminate];
	expect(@(app2.terminated)).toEventually(beTruthy());
	expect(@(completed)).toEventually(beTruthy());
});

describe(@"with a process identifier", ^{
	it(@"should wait for the process when Launch Services is not consulted", ^{
		SKIP_IF_RUNNING_ON_TRAVIS

		NSRunningApplication *app = [self launchTestApplicationWithEnvironment:nil];

		// No bundle identifier: this is what a privileged ShipIt sees, where
		// NSRunningApplication returns nothing for the user's session.
		SQRLTerminationListener *pidListener = [[SQRLTerminationListener alloc] initWithURL:self.testApplicationURL bundleIdentifier:nil processIdentifier:app.processIdentifier];

		__block id observed = nil;
		__block BOOL completed = NO;
		[[pidListener waitForTermination] subscribeNext:^(id x) {
			observed = x;
		} completed:^{
			completed = YES;
		}];

		expect(observed).toEventually(equal(@(app.processIdentifier)));
		expect(@(completed)).to(beFalsy());

		[app forceTerminate];
		expect(@(app.terminated)).toEventually(beTruthy());
		expect(@(completed)).toEventually(beTruthy());
	});

	it(@"should complete immediately for a process outside the bundle", ^{
		// The test runner itself is alive but is not the test application.
		SQRLTerminationListener *pidListener = [[SQRLTerminationListener alloc] initWithURL:self.testApplicationURL bundleIdentifier:nil processIdentifier:getpid()];

		__block BOOL completed = NO;
		__block BOOL sentNext = NO;
		[[pidListener waitForTermination] subscribeNext:^(id x) {
			sentNext = YES;
		} completed:^{
			completed = YES;
		}];

		expect(@(completed)).to(beTruthy());
		expect(@(sentNext)).to(beFalsy());
	});

	it(@"should complete immediately for a process that has already exited", ^{
		SKIP_IF_RUNNING_ON_TRAVIS

		NSRunningApplication *app = [self launchTestApplicationWithEnvironment:nil];
		pid_t pid = app.processIdentifier;
		[app forceTerminate];
		expect(@(app.terminated)).toEventually(beTruthy());

		SQRLTerminationListener *pidListener = [[SQRLTerminationListener alloc] initWithURL:self.testApplicationURL bundleIdentifier:nil processIdentifier:pid];

		__block BOOL completed = NO;
		[[pidListener waitForTermination] subscribeCompleted:^{
			completed = YES;
		}];

		expect(@(completed)).toEventually(beTruthy());
	});

	it(@"should report an instance once when Launch Services and the pid name the same process", ^{
		SKIP_IF_RUNNING_ON_TRAVIS

		NSRunningApplication *app = [self launchTestApplicationWithEnvironment:nil];

		SQRLTerminationListener *bothListener = [[SQRLTerminationListener alloc] initWithURL:self.testApplicationURL bundleIdentifier:self.testApplicationBundle.bundleIdentifier processIdentifier:app.processIdentifier];

		__block NSUInteger nexts = 0;
		__block BOOL completed = NO;
		[[bothListener waitForTermination] subscribeNext:^(id x) {
			nexts++;
		} completed:^{
			completed = YES;
		}];

		expect(@(nexts)).toEventually(equal(@1));
		expect(@(completed)).to(beFalsy());

		[app forceTerminate];
		expect(@(app.terminated)).toEventually(beTruthy());
		expect(@(completed)).toEventually(beTruthy());
		expect(@(nexts)).to(equal(@1));
	});
});

QuickSpecEnd
