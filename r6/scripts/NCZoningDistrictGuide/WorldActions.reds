// ======================================================================================
// Mod Name: NC Zoning District Guide
// File: WorldActions.reds
// Author: Spuddeh
// Description: The two things the guide can DO with a location: mark it, or go there.
//
//              Unguarded: it only ever sees Vector4 / Float / String, never an NCZLocation, so it
//              needs no @if(ModuleExists) and holds whatever the core's state.
//
//              THE MARKER IS NOT A WAYPOINT.
//
//              CustomPositionVariant (21) is a ROLE, not a look: the game assumes exactly one mappin
//              holds it, looks that mappin up, and WRITES to it. Registering a second one makes the
//              game write to the wrong mappin - it moves a script-registered pin to a coordinate
//              nobody chose and spawns a third waypoint. That is the cause of the "random waypoints"
//              reports against the checklist mods (spuddeh/perk-shard-checklist#2).
//
//              So this registers an ordinary POI marker instead, on a variant the waypoint logic does
//              not own. The player's own waypoint is never touched, and two markers can never
//              collide with it.
//
//              Routing then works because of two things:
//                1. ANY non-quest mappin can be player-tracked from the world map
//                   (CanPlayerTrackMappin = !CanQuestTrackMappin, and a quest-trackable mappin needs
//                   a journal entry in a Quest group - a POI marker has neither).
//                2. The GPS reads a tracked mappin's position LIVE. Move the mappin in the tracked
//                   slot and the breadcrumb trail redraws immediately, with no map open.
//
//              With Map Waypoint Bug Fixes 1.2.0 or later installed, SetWaypoint tracks the pin
//              itself through MappinSystem.TrackMappinByID, and no map has to open. Without it the
//              waypoint is tracked from the map, as a normal game action against an ordinary POI
//              pin - by MapFocus on the player's behalf, or by the player themselves if they turned
//              that off. From then on the guide repositions the same pin and the trail follows.
//              SetWaypoint therefore MOVES the existing mappin and never creates a second.
//
//              A SAVE KEEPS THE TRACKED SLOT. On game 2.5 it does not keep this ApartmentVariant
//              pin, so the slot can come back holding an id with no pin behind it. The id is kept in
//              persistent fields: after a load, a pin the save did restore is taken back and its
//              caption written again, and a slot left holding the id of a pin it did not restore is
//              emptied.
//
//              A CLEAR DESTROYS IT, in three steps - see ClearWaypoint. A deactivated mappin that is
//              kept is one the player can still see on the minimap and HUD.
// Mod Version: 1.1.1
// Credits: Spuddeh (SimpleLocationManager, the CET original)
// ======================================================================================

import NCZoningDistrictGuide.Config.*

// IMappin.GetDisplayName() returns the debugCaption, so a tag written into it identifies the marker
// from any controller hook without a side table mapping ids to mods.
public func NCZDG_MarkerTag() -> String { return "NCZDG"; }

public func NCZDG_MarkerCaption(title: String) -> String {
  return NCZDG_MarkerTag() + "|" + title;
}

// Close enough to count as arrived. Registry coordinates sit at a door, on a roof or inside a room,
// so this tolerates the last few metres the player cannot walk in a straight line.
//
// 20 is too generous for interiors: the coordinate is inside, and the player reaching the DOOR
// counts as arrival, so the waypoint clears on the threshold. 10 keeps the tolerance for an
// unreachable coordinate while letting the player get through the door.
//
// Too large and it clears early; too small and a coordinate the player cannot physically stand on
// never clears at all. It works together with the arming rule in NotifyMarkerDistance.
public func NCZDG_ArrivalRadius() -> Float { return 10.0; }

// Owns the single marker. A ScriptableSystem so it outlives the popup: a marker set from the guide
// must survive the guide closing.
public class NCZDGWorldActions extends ScriptableSystem {
  private let m_mappinId: NewMappinID;
  private let m_pinnedId: String;      // the NCZLocation.Id() the marker belongs to; "" = none
  private let m_pinnedPos: Vector4;
  private let m_confirmed: Bool;       // the mappin has resolved at least once; registration is async
  private let m_clearPending: Bool;    // an arrival clear is already scheduled
  private let m_armed: Bool;           // the player has been outside the arrival radius since it was set

  // Written into the save. NewMappinID is not a type the save is known to hold, so its value is
  // kept as a Uint64, and a persistent field cannot be a String, so the two strings are kept as
  // CNames. Zero means no marker was set when the game saved.
  private persistent let m_savedId: Uint64;
  private persistent let m_savedLoc: CName;
  private persistent let m_savedTitle: CName;
  private persistent let m_savedPos: Vector4;

  public final static func Get(gi: GameInstance) -> ref<NCZDGWorldActions> {
    return GameInstance.GetScriptableSystemsContainer(gi)
      .Get(n"NCZDGWorldActions") as NCZDGWorldActions;
  }

  // A marker is SET when a location owns it. The mappin outlives that: it is deactivated on a clear,
  // not destroyed, so the tracked slot it may be sitting in survives.
  public func HasPin() -> Bool {
    this.Reconcile();
    return this.m_mappinId.value != 0ul && !UnicodeStringEqual(this.m_pinnedId, "");
  }

  public func IsPinned(locId: String) -> Bool {
    return this.HasPin() && UnicodeStringEqual(locId, this.m_pinnedId);
  }

  private func HasMappin() -> Bool {
    return this.m_mappinId.value != 0ul;
  }

  // True once the marker holds the tracked slot. Until then it draws but does not route. With
  // autoTrackMarker on, SetWaypoint fills the slot through Map Waypoint Bug Fixes when it is
  // installed, and MapFocus.reds fills it from the open world map when it is not. The player can
  // always track the pin on the map themselves.
  public func IsRouting(gi: GameInstance) -> Bool {
    if !this.HasMappin() {
      return false;
    }
    let ms = GameInstance.GetMappinSystem(gi);
    if !IsDefined(ms) {
      return false;
    }
    let trackedId = ms.GetManuallyTrackedMappinID();
    return trackedId.value == this.m_mappinId.value;
  }

  // The map can destroy the marker with no notification, so held state is re-checked before it is
  // trusted.
  //
  // RegisterMappin is ASYNC: GetMappin(id) returns null for the first frames after registering, even
  // though the id is real. A reconcile that treats null as "destroyed" therefore deletes the marker it
  // just created. Nothing is released until the mappin has been seen alive at least once.
  private func Reconcile() -> Void {
    if this.m_mappinId.value == 0ul {
      return;
    }
    let ms = GameInstance.GetMappinSystem(this.GetGameInstance());
    if !IsDefined(ms) {
      return;
    }
    if IsDefined(ms.GetMappin(this.m_mappinId)) {
      this.m_confirmed = true;
      return;
    }
    if !this.m_confirmed {
      return;
    }
    let empty: NewMappinID;
    this.m_mappinId = empty;
    this.m_pinnedId = "";
    this.m_confirmed = false;
    this.Forget();
    NCZDGLog("[SYNC] the marker was destroyed elsewhere - releasing it");
  }

  private func Remember(title: String) -> Void {
    this.m_savedId = this.m_mappinId.value;
    this.m_savedLoc = StringToName(this.m_pinnedId);
    this.m_savedTitle = StringToName(title);
    this.m_savedPos = this.m_pinnedPos;
  }

  private func Forget() -> Void {
    let zero: Vector4;
    this.m_savedId = 0ul;
    this.m_savedLoc = n"";
    this.m_savedTitle = n"";
    this.m_savedPos = zero;
  }

  // Fills the tracked slot without the world map, when the setting asks for it and Map Waypoint Bug
  // Fixes provides the call. A pin already in the slot is left alone.
  private func AutoTrack(ms: ref<MappinSystem>) -> Void {
    let cfg = NCZDGConfig.Get();
    if !IsDefined(cfg) || !cfg.autoTrackMarker || !NCZDG_CanTrackFromScript() {
      return;
    }
    let slot = ms.GetManuallyTrackedMappinID();
    if slot.value == this.m_mappinId.value {
      return;
    }
    NCZDG_TrackFromScript(ms, this.m_mappinId);
    NCZDGLog("[MARK] tracked the waypoint without the map");
  }

  // A loaded save can put the marker back, while the fields that name it are not persistent. Taking
  // it back is retried a few times, because a restored pin can take a moment to appear in the
  // MappinSystem.
  private func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if this.m_savedId == 0ul || this.m_mappinId.value != 0ul {
      return;
    }
    this.ScheduleAdopt(this.GetGameInstance(), 0);
  }

  private func ScheduleAdopt(gi: GameInstance, attempt: Int32) -> Void {
    let cb = new NCZDGAdoptCallback();
    cb.gi = gi;
    cb.attempt = attempt;
    GameInstance.GetDelaySystem(gi).DelayCallback(cb, 1.0);
  }

  public func AdoptSaved(gi: GameInstance, attempt: Int32) -> Void {
    if this.m_savedId == 0ul || this.m_mappinId.value != 0ul {
      return;
    }
    let ms = GameInstance.GetMappinSystem(gi);
    if !IsDefined(ms) {
      return;
    }
    let id: NewMappinID;
    id.value = this.m_savedId;
    if IsDefined(ms.GetMappin(id)) {
      this.m_mappinId = id;
      this.m_pinnedId = NameToString(this.m_savedLoc);
      this.m_pinnedPos = this.m_savedPos;
      this.m_confirmed = true;
      this.m_armed = false;
      let title = NameToString(this.m_savedTitle);
      ms.SetMappinDebugCaption(id, NCZDG_MarkerCaption(title));
      NCZDGLog(s"[SYNC] took back the saved marker on '\(title)' id=\(id.value) routing=\(this.IsRouting(gi))");
      return;
    }
    if attempt >= NCZDG_AdoptAttempts() {
      // A save keeps the tracked slot but not an ApartmentVariant pin, so the slot can come back
      // holding an id with no pin behind it. Untrack only when the slot holds this marker's id.
      let slot = ms.GetManuallyTrackedMappinID();
      if slot.value == this.m_savedId {
        ms.UntrackMappin();
      }
      NCZDGLog(s"[SYNC] the save did not keep marker id=\(this.m_savedId) - forgetting it");
      this.Forget();
      return;
    }
    this.ScheduleAdopt(gi, attempt + 1);
  }

  // Never creates a second mappin. One marker exists per session and moves between locations.
  //
  // A NewMappinID read inline off the call (GetNewMappinID().value) yields a heap pointer, not the
  // id. Bind the struct to a local first, always.
  public func SetWaypoint(gi: GameInstance, pos: Vector4, locId: String, title: String) -> Bool {
    let ms = GameInstance.GetMappinSystem(gi);
    if !IsDefined(ms) {
      return false;
    }

    if this.HasMappin() && IsDefined(ms.GetMappin(this.m_mappinId)) {
      ms.SetMappinActive(this.m_mappinId, true);
      ms.SetMappinPosition(this.m_mappinId, pos);
      ms.SetMappinDebugCaption(this.m_mappinId, NCZDG_MarkerCaption(title));
      this.m_pinnedId = locId;
      this.m_pinnedPos = pos;
      this.m_armed = false;
      this.Remember(title);

      NCZDGLog(s"[MARK] moved the marker to '\(title)' \(pos) routing=\(this.IsRouting(gi))");
      this.AutoTrack(ms);
      return true;
    }

    // MappinData is an importonly struct: declare a local, never `new`.
    //
    // VARIANT: ApartmentVariant is proven trackable from the map, which is the only property that
    //   matters - it is not CustomPositionVariant, and it is not quest-grouped, so the waypoint logic
    //   does not own it and CanPlayerTrackMappin allows it. Everything else the variant carries (icon,
    //   and the UI-MappinTypes-Apartment LocKeys) is overridden on the controllers.
    //
    // NO SCRIPTDATA. A GameplayRoleMappinData was attached here to buy MappinUISpawnProfile.Always, so
    //   the world pin would stop vanishing at distance. It also routes the mappin to the GameplayRole
    //   UI profile - the loot / clue / scanning family, which are world-space ANNOTATIONS rather than
    //   navigation destinations - and the GPS trail became unreliable from that build onward, on the
    //   same locations that had routed before it.
    //
    //   Routing is the feature. A pin that fades out at long range costs the player nothing, because
    //   the trail is what they navigate by. Leave scriptData null.
    // The variant governs two surfaces at once and they want different things.
    //
    //   MAP: only some variants are drawn on the world map at all, and this must be one of them - the
    //     map is where the player finds the marker and tracks it, and nothing substitutes for that.
    //     ApartmentVariant qualifies; Zzz10_RemoteControlDrivingVariant does not.
    //   HUD: the variant also picks the spawn profile. Every map-visible variant lands on
    //     MappinUISpawnProfile.MediumRange (spawn 100m, despawn 120m), so the HUD pin does not exist
    //     beyond 100m. MapMarker.reds overrides the profile instead of trading the map away for it.
    //
    // active must be true or the HUD pin does not appear until the mappin is tracked. (The "never set
    // active" rule holds only for CustomPositionVariant waypoints, where the field is inert.)
    let data: MappinData;
    data.mappinType = t"Mappins.DefaultStaticMappin";
    data.variant = gamedataMappinVariant.ApartmentVariant;
    data.active = true;
    data.visibleThroughWalls = true;
    data.debugCaption = NCZDG_MarkerCaption(title);

    this.m_mappinId = ms.RegisterMappin(data, pos);
    this.m_pinnedId = locId;
    this.m_pinnedPos = pos;
    this.m_armed = false;
    this.Remember(title);

    NCZDGLog(s"[MARK] registered the marker on '\(title)' \(pos) id=\(this.m_mappinId.value)");
    this.AutoTrack(ms);
    return true;
  }

  // Clears the waypoint on arrival. Arrival is noticed by the mappin controllers' own hooks
  // (NCZDG_CheckArrival in MapMarker.reds), so nothing here polls for it.
  //
  // ONE HOP, and it is not a poll. The caller is inside a mappin controller hook, and destroying a
  // mappin from inside its own controller's callback is the re-entrancy that has already produced
  // one CTD here. Arrival happens during ordinary GAMEPLAY, where DelaySystem is reliable - the
  // game-time trap applies to delays scheduled with a menu open.
  // Fed by the mappin controllers as the player moves. Arming is why a waypoint set on somewhere
  // you are ALREADY standing does not clear itself a second later: arrival means "was away from it,
  // now is not", so the player has to leave the radius once before reaching it counts.
  public func NotifyMarkerDistance(gi: GameInstance, dist: Float) -> Void {
    if dist > NCZDG_ArrivalRadius() {
      this.m_armed = true;
      return;
    }
    if !this.m_armed {
      return;
    }
    this.RequestArrivalClear(gi);
  }

  public func RequestArrivalClear(gi: GameInstance) -> Void {
    if this.m_clearPending || !this.HasPin() {
      return;
    }
    this.m_clearPending = true;
    let cb = new NCZDGArrivalClearCallback();
    cb.gi = gi;
    GameInstance.GetDelaySystem(gi).DelayCallback(cb, 0.1);
  }

  public func DoArrivalClear(gi: GameInstance) -> Void {
    this.m_clearPending = false;
    if !this.HasPin() {
      return;
    }
    NCZDGLog(s"[MARK] arrived at '\(this.m_pinnedId)' - clearing the waypoint");
    this.ClearWaypoint(gi);
  }


  // CLEARING MEANS GONE: no pin left on the world map, the minimap or the HUD, and nothing routing.
  //
  // Deactivating alone is not clearing - an inactive mappin stays TRACKED, and the GPS keeps routing
  // to a destination it can no longer update, a ghost trail to nowhere. Destroying alone is not
  // clearing either, because a destroyed mappin that was ever tracked leaves its widget behind. The
  // sequence below does all three parts in the only order that leaves nothing: deactivate, untrack,
  // destroy.
  //
  // The tracked slot is emptied, and the next waypoint refills it on its own, through AutoTrack or
  // through MapFocus on the open map.
  public func ClearWaypoint(gi: GameInstance) -> Void {
    if !this.HasPin() {
      return;
    }
    let ms = GameInstance.GetMappinSystem(gi);
    if IsDefined(ms) {
      // DEACTIVATE BEFORE DESTROYING, and do not reorder this.
      //
      // Destroying a mappin that has ever been tracked STRANDS its widget: the pin stays drawn on the
      // HUD and minimap with nothing behind it, until something rebuilds the player model. That is a
      // base-game bug - MapWaypointBugFixes carries the same remedy for vanilla's own destroy path.
      // Deactivating first sends the widget back through the normal teardown, so the destroy has
      // nothing left to orphan.
      ms.SetMappinActive(this.m_mappinId, false);

      // Untrack only when the slot actually holds this waypoint: UntrackMappin() takes no argument
      // and clears whatever is tracked, so calling it blind drops one the player set themselves.
      let slot = ms.GetManuallyTrackedMappinID();
      if slot.value == this.m_mappinId.value {
        ms.UntrackMappin();
      }
      ms.UnregisterMappin(this.m_mappinId);
    }
    let empty: NewMappinID;
    this.m_mappinId = empty;
    this.m_pinnedId = "";
    this.m_confirmed = false;
    this.m_armed = false;
    this.Forget();
    NCZDGLog("[MARK] waypoint cleared - deactivated, untracked and destroyed");
  }
}

// DEV ONLY. Strip with Logging.reds at M7.
//
// Only the game writes the marker's tracked flag, and it can clear it at any time with no
// notification. A state read taken when the guide happens to be open cannot show WHEN the flag was
// lost, and a trail that does not stay is a question about when.
// One shot, scheduled by RequestArrivalClear. Exists only to get the destroy off the mappin
// controller's own callback; it never reschedules itself.
public class NCZDGArrivalClearCallback extends DelayCallback {
  public let gi: GameInstance;

  public func Call() -> Void {
    let actions = NCZDGWorldActions.Get(this.gi);
    if IsDefined(actions) {
      actions.DoArrivalClear(this.gi);
    }
  }
}

// One second apart, so a restored pin has ten seconds of game time to appear.
public func NCZDG_AdoptAttempts() -> Int32 { return 10; }

public class NCZDGAdoptCallback extends DelayCallback {
  public let gi: GameInstance;
  public let attempt: Int32;

  public func Call() -> Void {
    let actions = NCZDGWorldActions.Get(this.gi);
    if IsDefined(actions) {
      actions.AdoptSaved(this.gi, this.attempt);
    }
  }
}

// Map Waypoint Bug Fixes 1.2.0 and later binds the engine's queued track call to script. Without
// it, the tracked slot can be filled only from the open world map.
@if(ModuleExists("MapWaypointBugFixes.Tracking"))
public func NCZDG_CanTrackFromScript() -> Bool { return true; }

@if(!ModuleExists("MapWaypointBugFixes.Tracking"))
public func NCZDG_CanTrackFromScript() -> Bool { return false; }

@if(ModuleExists("MapWaypointBugFixes.Tracking"))
public func NCZDG_TrackFromScript(ms: ref<MappinSystem>, id: NewMappinID) -> Void {
  ms.TrackMappinByID(id);
}

@if(!ModuleExists("MapWaypointBugFixes.Tracking"))
public func NCZDG_TrackFromScript(ms: ref<MappinSystem>, id: NewMappinID) -> Void {}

// False while mounted. The game models a vehicle teleport by moving the VEHICLE and letting the
// mount carry the player; moving a mounted player alone is unmodelled.
public func NCZDG_CanTeleport(gi: GameInstance) -> Bool {
  let player = GameInstance.GetPlayerSystem(gi).GetLocalPlayerMainGameObject();
  if !IsDefined(player) {
    return false;
  }
  return !VehicleComponent.IsMountedToVehicle(gi, player);
}

public func NCZDG_TeleportTo(gi: GameInstance, pos: Vector4, yaw: Float) -> Void {
  let player = GameInstance.GetPlayerSystem(gi).GetLocalPlayerMainGameObject();
  if !IsDefined(player) {
    return;
  }
  // EulerAngles is importonly too: declare, do not `new`. Order is (roll, pitch, yaw).
  let angles: EulerAngles;
  angles.Roll = 0.0;
  angles.Pitch = 0.0;
  angles.Yaw = yaw;

  GameInstance.GetTeleportationFacility(gi).Teleport(player, pos, angles);
  NCZDGLog(s"actions: teleported to (\(pos.X), \(pos.Y), \(pos.Z)) yaw \(yaw)");
}

// Runs after the popup has closed. The popup holds UIGameContext.ModalPopup and pins time dilation
// at ~1e-6, and a long-distance teleport triggers world streaming, which needs a running clock and
// no modal. Vanilla's DEBUG_Teleport closes the world map before teleporting for the same reason.
public class NCZDGTeleportCallback extends DelayCallback {
  public let gi: GameInstance;
  public let pos: Vector4;
  public let yaw: Float;

  public func Call() -> Void {
    NCZDG_TeleportTo(this.gi, this.pos, this.yaw);
  }
}
