// What the Shortcuts actions (CrystallIntents.swift) call in the launcher.
// Implemented in CrystallShortcuts.m.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Instance (profile) names, sorted
NSArray<NSString *> *CrystallIntentInstanceNames(void);
// Every world of every instance, as @[instance, world folder], most recently played first
NSArray<NSArray<NSString *> *> *CrystallIntentWorlds(void);
// Every saved server of every instance, as @[instance, address, name]
NSArray<NSArray<NSString *> *> *CrystallIntentServers(void);
// Selects the instance and starts it, opening the world if one is given
void CrystallIntentPlay(NSString *instance, NSString *_Nullable world);
// Selects the instance, starts it and joins the server (host or host:port)
void CrystallIntentJoin(NSString *instance, NSString *address);

// The same for every game directory (Documents/instances/<name>), the one in use first
NSArray<NSString *> *CrystallIntentDirectoryNames(void);
// @[directory, instance key, instance name, version]
NSArray<NSArray<NSString *> *> *CrystallIntentAllInstances(void);
// @[directory, instance key, world folder], most recently played first
NSArray<NSArray<NSString *> *> *CrystallIntentAllWorlds(void);
// @[directory, instance key, address, name]
NSArray<NSArray<NSString *> *> *CrystallIntentAllServers(void);
// Switches to the game directory (if another one is in use), selects the instance and starts it,
// opening the world or joining the server if one is given
void CrystallIntentStart(NSString *directory, NSString *instance, NSString *_Nullable world, NSString *_Nullable server);

NS_ASSUME_NONNULL_END
