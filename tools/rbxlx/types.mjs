// Property types for everything default.project.json may set. The type decides the XML tag, so an unknown
// property is an error: a wrong tag makes Studio drop the value without saying so.

export const ENUMS = {
  Technology: { Legacy: 0, Voxel: 1, Compatibility: 2, ShadowMap: 3, Future: 4, Unified: 5 },
  LightingStyle: { Realistic: 0, Soft: 1 },
  ZIndexBehavior: { Global: 0, Sibling: 1 },
  DevComputerMovementMode: { UserChoice: 0, KeyboardMouse: 1, ClickToMove: 2, Scriptable: 3 },
  DevTouchMovementMode: { UserChoice: 0, Thumbstick: 1, DPad: 2, Thumbpad: 3, ClickToMove: 4, Scriptable: 5, DynamicThumbstick: 6 },
  ReverbType: { NoReverb: 0, GenericReverb: 1, PaddedCell: 2, Room: 3, Bathroom: 4, LivingRoom: 5, StoneRoom: 6, Auditorium: 7, ConcertHall: 8, Cave: 9, Arena: 10, Hangar: 11 },
};

const CLASSES = {
  Instance: { Archivable: "bool" },
  Folder: {},
  Workspace: {
    StreamingEnabled: "bool", FallenPartsDestroyHeight: "float", Gravity: "float", GlobalWind: "Vector3",
    TouchesUseCollisionGroups: "bool",
  },
  Lighting: {
    Ambient: "Color3", OutdoorAmbient: "Color3", Brightness: "float", ClockTime: null, TimeOfDay: "string",
    ColorShift_Top: "Color3", ColorShift_Bottom: "Color3", EnvironmentDiffuseScale: "float",
    EnvironmentSpecularScale: "float", ExposureCompensation: "float", GeographicLatitude: "float",
    GlobalShadows: "bool", FogColor: "Color3", FogStart: "float", FogEnd: "float", ShadowSoftness: "float",
    Technology: "token:Technology", LightingStyle: "token:LightingStyle", PrioritizeLightingQuality: "bool",
  },
  Players: { CharacterAutoLoads: "bool", RespawnTime: "float", MaxPlayersInternal: "int", PreferredPlayersInternal: "int" },
  ReplicatedStorage: {}, ReplicatedFirst: {}, ServerScriptService: { LoadStringEnabled: "bool" }, ServerStorage: {},
  StarterPlayer: {
    EnableMouseLockOption: "bool", AutoJumpEnabled: "bool", CameraMaxZoomDistance: "float", CameraMinZoomDistance: "float",
    CharacterWalkSpeed: "float", LoadCharacterAppearance: "bool",
    DevComputerMovementMode: "token:DevComputerMovementMode", DevTouchMovementMode: "token:DevTouchMovementMode",
  },
  StarterPlayerScripts: {}, StarterCharacterScripts: {},
  StarterGui: { ResetPlayerGuiOnSpawn: "bool", ShowDevelopmentGui: "bool" },
  StarterPack: {},
  SoundService: {
    AmbientReverb: "token:ReverbType", DistanceFactor: "float", DopplerScale: "float", RolloffScale: "float",
    RespectFilteringEnabled: "bool",
  },
  Script: { Source: "ProtectedString", Disabled: "bool" },
  LocalScript: { Source: "ProtectedString", Disabled: "bool" },
  ModuleScript: { Source: "ProtectedString" },
};

export const SERVICES = new Set([
  "Workspace", "Lighting", "Players", "ReplicatedStorage", "ReplicatedFirst", "ServerScriptService", "ServerStorage",
  "StarterPlayer", "StarterGui", "StarterPack", "SoundService", "TextChatService", "Chat", "Teams",
  // Not services, but Rojo also infers them from their name inside StarterPlayer.
  "StarterPlayerScripts", "StarterCharacterScripts",
]);

export function isKnownClass(className) {
  return className in CLASSES;
}

export function propertyType(className, name) {
  if (name === "Name") return "string";
  const type = CLASSES[className]?.[name] ?? CLASSES.Instance[name];
  if (type === undefined) throw new Error(`no XML type known for ${className}.${name}; add it to tools/rbxlx/types.mjs`);
  return type;
}

export const isPropertyKnown = (className, name) =>
  name === "Name" || CLASSES[className]?.[name] !== undefined || CLASSES.Instance[name] !== undefined;
