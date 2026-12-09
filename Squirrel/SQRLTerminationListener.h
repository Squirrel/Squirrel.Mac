//
//  SQRLTerminationListener.h
//  Squirrel
//
//  Created by Justin Spahr-Summers on 2013-10-04.
//  Copyright (c) 2013 GitHub. All rights reserved.
//

#import <Cocoa/Cocoa.h>

@class RACSignal;

// Waits for the termination of a GUI application.
@interface SQRLTerminationListener : NSObject

// Initializes the receiver to wait for termination of the app at the given
// location.
//
// bundleURL - The URL to the application bundle to watch. This must not be nil.
// bundleID  - The identifier of the application bundle to watch. This must not
//             be nil.
- (id)initWithURL:(NSURL *)bundleURL bundleIdentifier:(NSString *)bundleID;

// Initializes the receiver to wait for termination of the app at the given
// location, including a specific process that Launch Services may not list.
//
// bundleURL         - The URL to the application bundle to watch. This must not
//                     be nil.
// bundleID          - The identifier of the application bundle to watch. May be
//                     nil, in which case only `processIdentifier` is watched.
// processIdentifier - A process known to be running the application, watched
//                     directly as long as its executable is inside `bundleURL`.
//                     Pass 0 for none.
- (id)initWithURL:(NSURL *)bundleURL bundleIdentifier:(NSString *)bundleID processIdentifier:(pid_t)processIdentifier;

// Lazily waits for termination of all instances of the application identified
// at initialization.
//
// Returns a signal which sends an `NSRunningApplication` for each instance of
// the application found through Launch Services, and an `NSNumber` holding the
// pid for a process identifier that Launch Services did not list, each before
// the instance terminates. Completes on a background scheduler once every
// instance has exited.
- (RACSignal *)waitForTermination;

@end
