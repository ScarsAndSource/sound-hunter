// Enum names and items. "Name=value" sets the value; otherwise values count up from the previous one.
const SOURCE = `
AlphaMode: Overlay Transparency TintMask
AnimationPriority: Idle Movement Action Action2 Action3 Action4 Core=1000
ApplyStrokeMode: Contextual Border
AspectType: FitWithinMaxSize ScaleWithParentSize
AutomaticSize: None X Y XY
Axis: X Y Z
BorderMode: Outline Middle Inset
BorderStrokePosition: Outer Center Inner
ButtonStyle: Custom RobloxButtonDefault RobloxButton RobloxRoundButton RobloxRoundDefaultButton RobloxRoundDropdownButton
CameraMode: Classic LockFirstPerson
CameraType: Fixed Attach Watch Track Follow Custom Scriptable Orbital
CollisionFidelity: Default Hull Box PreciseConvexDecomposition
ContextActionPriority: Low=1000 Medium=2000 Default=2000 High=3000
ContextActionResult: Sink Pass
CoreGuiType: PlayerList Health Backpack Chat All EmotesMenu SelfView Captures AvatarSwitcher
CurrencyType: Default Robux Tix
DataStoreRequestType: GetAsync SetIncrementAsync UpdateAsync GetSortedAsync SetIncrementSortedAsync OnUpdate ListAsync GetVersionAsync RemoveVersionAsync StandardRead StandardWrite StandardList StandardRemove OrderedRead OrderedWrite OrderedList OrderedRemove
DevComputerCameraMovementMode: UserChoice Classic Follow Orbital CameraToggle
DevComputerMovementMode: UserChoice KeyboardMouse ClickToMove Scriptable
DevTouchCameraMovementMode: UserChoice Classic Follow Orbital
DevTouchMovementMode: UserChoice Thumbstick DPad Thumbpad ClickToMove Scriptable DynamicThumbstick
DisplaySize: Small Medium Large
DominantAxis: Width Height
EasingDirection: In Out InOut
EasingStyle: Linear Sine Back Quad Quart Quint Bounce Elastic Exponential Circular Cubic
ElasticBehavior: WhenScrollable Always Never
FieldOfViewMode: Vertical Diagonal MaxAxis
FillDirection: Horizontal Vertical
FluidForces: Default Experimental
Font: Legacy Arial ArialBold SourceSans SourceSansBold SourceSansLight SourceSansItalic Bodoni Garamond Cartoon Code Highway SciFi Arcade Fantasy Antique SourceSansSemibold Gotham GothamMedium GothamBold GothamBlack AmaticSC Bangers Creepster DenkOne Fondamento FredokaOne GrenzeGotisch IndieFlower JosefinSans Jura Kalam LuckiestGuy Merriweather Michroma Nunito Oswald PatrickHand PermanentMarker Roboto RobotoCondensed RobotoMono Sarpanch SpecialElite TitilliumWeb Ubuntu BuilderSans BuilderSansMedium BuilderSansBold BuilderSansExtraBold Arimo ArimoBold Unknown=100
FontSize: Size8 Size9 Size10 Size11 Size12 Size14 Size18 Size24 Size36 Size48 Size28 Size32 Size42 Size60 Size96
FontStyle: Normal Italic
FontWeight: Thin=100 ExtraLight=200 Light=300 Regular=400 Medium=500 SemiBold=600 Bold=700 ExtraBold=800 Heavy=900
FrameStyle: Custom ChatBlue RobloxSquare RobloxRound ChatGreen ChatRed DropShadow
GuiState: Idle Hover Press NonInteractable
GuiType: Core Custom PlayerNameplates CustomBillboards CoreBillboards
HandlesStyle: Resize Movement
HapticEffectType: Custom UIHover UIClick UINotification GameplayExplosion GameplayCollision
HighlightDepthMode: AlwaysOnTop Occluded
HorizontalAlignment: Center Left Right
HumanoidDisplayDistanceType: Viewer Subject None
HumanoidHealthDisplayType: DisplayWhenDamaged AlwaysOn AlwaysOff
HumanoidRigType: R6 R15
HumanoidStateType: FallingDown Ragdoll GettingUp Jumping Swimming Freefall Flying Landed Running RunningNoPhysics=10 StrafingNoPhysics Climbing Seated Physics Dead PlatformStanding=14 None=18
InfoType: Asset Product GamePass Subscription Bundle
InputSink: None All
ItemLineAlignment: Automatic Start Center End Stretch
KeyCode: Unknown=0 Backspace=8 Tab=9 Clear=12 Return=13 Pause=19 Escape=27 Space=32 QuotedDouble=34 Hash=35 Dollar=36 Percent=37 Ampersand=38 Quote=39 LeftParenthesis=40 RightParenthesis=41 Asterisk=42 Plus=43 Comma=44 Minus=45 Period=46 Slash=47 Zero=48 One Two Three Four Five Six Seven Eight Nine Colon=58 Semicolon=59 LessThan=60 Equals=61 GreaterThan=62 Question=63 At=64 LeftBracket=91 BackSlash=92 RightBracket=93 Caret=94 Underscore=95 Backquote=96 A=97 B C D E F G H I J K L M N O P Q R S T U V W X Y Z LeftCurly=123 Pipe=124 RightCurly=125 Tilde=126 Delete=127 KeypadZero=256 KeypadOne KeypadTwo KeypadThree KeypadFour KeypadFive KeypadSix KeypadSeven KeypadEight KeypadNine KeypadPeriod KeypadDivide KeypadMultiply KeypadMinus KeypadPlus KeypadEnter KeypadEquals Up=273 Down=274 Right=275 Left=276 Insert=277 Home=278 End=279 PageUp=280 PageDown=281 F1=282 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12 F13 F14 F15 NumLock=300 CapsLock=301 ScrollLock=302 RightShift=303 LeftShift=304 RightControl=305 LeftControl=306 RightAlt=307 LeftAlt=308 RightMeta=309 LeftMeta=310 LeftSuper=311 RightSuper=312 Mode=313 Compose=314 Help=315 Print=316 SysReq=317 Break=318 Menu=319 Power=320 Euro=321 Undo=322 ButtonX=1000 ButtonY=1001 ButtonA=1002 ButtonB=1003 ButtonR1=1004 ButtonL1=1005 ButtonR2=1006 ButtonL2=1007 ButtonR3=1008 ButtonL3=1009 ButtonStart=1010 ButtonSelect=1011 DPadLeft=1012 DPadRight=1013 DPadUp=1014 DPadDown=1015 Thumbstick1=1016 Thumbstick2=1017 MouseLeftButton=1018 MouseRightButton=1019 MouseMiddleButton=1020 MouseBackButton=1021 MouseNoButton=1022 MouseX=1023 MouseY=1024 MousePosition=1025 Touch=1026 MouseWheel=1027 TrackpadPan=1028 TrackpadPinch=1029
KeyCodeStringFormat: Default Short
LightingStyle: Realistic Soft
LineJoinMode: Round Bevel Miter
ListenerLocation: Default None Character Camera
ListenerType: Camera CFrame ObjectPosition ObjectCFrame
Material: Plastic=256 SmoothPlastic=272 Neon=288 Wood=512 WoodPlanks=528 Marble=784 Basalt=788 Slate=800 CrackedLava=804 Concrete=816 Limestone=820 Granite=832 Pavement=836 Brick=848 Pebble=864 Cobblestone=880 Rock=896 Sandstone=912 CorrodedMetal=1040 DiamondPlate=1056 Foil=1072 Metal=1088 Grass=1280 LeafyGrass=1284 Sand=1296 Fabric=1312 Snow=1328 Mud=1344 Ground=1360 Asphalt=1376 Salt=1392 Ice=1536 Glacier=1552 Glass=1568 ForceField=1584 Air=1792 Water=2048 Cardboard=2304 Carpet=2305 CeramicTiles=2306 ClayRoofTiles=2307 RoofShingles=2308 Leather=2309 Plaster=2310 Rubber=2311
MembershipType: None BuildersClub TurboBuildersClub OutrageousBuildersClub Premium
MeshType: Head Torso Wedge Sphere Cylinder FileMesh Brick Prism Pyramid ParallelRamp RightAngleRamp CornerWedge
ModelStreamingMode: Default Atomic Persistent PersistentPerPlayer Nonatomic
MouseBehavior: Default LockCenter LockCurrentPosition
NormalId: Right Top Back Left Bottom Front
OrthographicMode: Automatic Manual
OverrideMouseIconBehavior: None ForceShow ForceHide
PartType: Ball Block Cylinder Wedge CornerWedge
ParticleEmitterShape: Box Sphere Cylinder Disc
ParticleEmitterShapeInOut: Outward Inward InAndOut
ParticleEmitterShapeStyle: Volume Surface
ParticleFlipbookLayout: None Grid2x2 Grid4x4 Grid8x8 Custom
ParticleFlipbookMode: Loop OneShot PingPong Random
ParticleOrientation: FacingCamera FacingCameraWorldUp VelocityParallel VelocityPerpendicular
Platform: Windows OSX IOS Android XBoxOne PS4 PS3 XBox360 WiiU NX Ouya AndroidTV Chromecast Linux SteamOS WebOS DOS BeOS UWP PS5 MetaOS None
PlaybackState: Begin Delayed Playing Paused Completed Cancelled
PlayerActions: CharacterForward CharacterBackward CharacterLeft CharacterRight CharacterJump
PreferredInput: KeyboardAndMouse Gamepad Touch
PreferredTextSize: Medium=1 Large Larger Largest
ProductPurchaseDecision: NotProcessedYet PurchaseGranted
ProjectionType: Perspective Orthographic
QualityLevel: Automatic Level01 Level02 Level03 Level04 Level05 Level06 Level07 Level08 Level09 Level10 Level11 Level12 Level13 Level14 Level15 Level16 Level17 Level18 Level19 Level20 Level21
RaycastFilterType: Exclude Include
RenderFidelity: Automatic Precise Performance
RenderPriority: First=0 Input=100 Camera=200 Character=300 Last=2000
ReverbType: NoReverb GenericReverb PaddedCell Room Bathroom LivingRoom StoneRoom Auditorium ConcertHall Cave Arena Hangar CarpettedHallway Hallway StoneCorridor Alley Forest City Mountains Quarry Plain ParkingLot SewerPipe UnderWater
RollOffMode: Inverse Linear LinearSquare InverseTapered
RolloutState: Default Disabled Enabled
RotationOrder: XYZ XZY YZX YXZ ZXY ZYX
ResamplerMode: Default Pixelated
RunContext: Legacy Server Client Plugin
SafeAreaCompatibility: None FullscreenExtension
SavedQualitySetting: Automatic QualityLevel1 QualityLevel2 QualityLevel3 QualityLevel4 QualityLevel5 QualityLevel6 QualityLevel7 QualityLevel8 QualityLevel9 QualityLevel10
ScaleType: Stretch Slice Tile Fit Crop
ScreenInsets: None DeviceSafeInsets CoreUISafeInsets TopbarSafeInsets
ScreenOrientation: LandscapeLeft LandscapeRight LandscapeSensor Portrait Sensor
ScrollBarInset: None ScrollBar Always
ScrollingDirection: X=1 Y=2 XY=4
SelectionBehavior: Escape Stop
SignalBehavior: Default Immediate Deferred AncestryDeferred
SizeConstraint: RelativeXY RelativeXX RelativeYY
SortOrder: Name Custom LayoutOrder
StrokeSizingMode: FixedSize ScaledSize
SurfaceGuiShape: Flat CurvedHorizontally
SurfaceGuiSizingMode: FixedSize PixelsPerStud
SurfaceType: Smooth Glue Weld Studs Inlet Universal Hinge Motor SteppingMotor SmoothNoOutlines=10
SwipeDirection: Right Left Up Down None
TableMajorAxis: RowMajor ColumnMajor
Technology: Legacy=0 Voxel=1 Compatibility=2 ShadowMap=3 Future=4 Unified=5
TextDirection: Auto LeftToRight RightToLeft
TextInputType: Default NoSuggestions Number Email Phone Password PasswordShown Username OneTimePassword NewPassword NewPasswordShown
TextTruncate: None AtEnd SplitWord
TextXAlignment: Left Right Center
TextYAlignment: Top Center Bottom
TextureMode: Stretch Wrap Static
TouchCameraMovementMode: Default Classic Follow Orbital
TouchMovementMode: Default Thumbstick DPad Thumbpad ClickToMove DynamicThumbstick
TweenStatus: Canceled Completed
UIDragDetectorBoundingBehavior: Automatic EntireObject HitPoint
UIDragDetectorDragRelativity: Absolute Relative
UIDragDetectorDragSpace: Parent LayerCollector Reference
UIDragDetectorDragStyle: TranslatePlane TranslateLine Rotate Scriptable
UIDragDetectorResponseStyle: Offset Scale CustomOffset CustomScale
UIDragSpeedAxisMapping: XY XX YY
UIFlexAlignment: None Fill SpaceAround SpaceBetween SpaceEvenly
UIFlexMode: None Grow Shrink Fill Custom
UITheme: Light Dark
UserInputState: Begin Change End Cancel None
UserInputType: MouseButton1 MouseButton2 MouseButton3 MouseWheel MouseMovement Touch=7 Keyboard Focus Accelerometer Gyro Gamepad1 Gamepad2 Gamepad3 Gamepad4 Gamepad5 Gamepad6 Gamepad7 Gamepad8 TextInput InputMethod None
VerticalAlignment: Center Top Bottom
VerticalScrollBarPosition: Right Left
VibrationMotor: Large Small LeftTrigger RightTrigger LeftHand RightHand
VolumetricAudio: Disabled Automatic Enabled
VirtualInputMode: None Recording Playing
WrapLayerAutoSkin: Disabled EnabledPreserve EnabledOverride
ZIndexBehavior: Global Sibling
ActuatorRelativeTo: Attachment0 Attachment1 World
ActuatorType: None Motor Servo
BulkMoveMode: FireAllEvents FireCFrameChanged
GradientTileMode: Clamp Repeat Mirror
GradientType: Linear Radial Conical Elliptical
AdornCullingMode: Automatic Never
AccessModifierType: Allow Deny
AnimatorRetargetingMode: Default Disabled Enabled
AssetTypeVerification: Default ClientOnly Always
AudioSubType: Music=1 SoundEffect=2
AvatarItemType: Asset=1 Bundle=2
BodyPart: Head Torso LeftArm RightArm LeftLeg RightLeg
BodyPartR15: Head UpperTorso LowerTorso LeftFoot LeftLowerLeg LeftUpperLeg RightFoot RightLowerLeg RightUpperLeg LeftHand LeftLowerArm LeftUpperArm RightHand RightLowerArm RightUpperArm RootPart Unknown=17
ChatColor: Blue Green Red White
ChatVersion: LegacyChatService TextChatService
CloseReason: Unknown RobloxMaintenance DeveloperShutdown DeveloperUpdate ServerEmpty OutOfMemory
ComputerMovementMode: Default KeyboardMouse ClickToMove
ComputerCameraMovementMode: Default Classic Follow Orbital CameraToggle
ExplosionType: NoCraters Craters
FriendStatus: Unknown NotFriend Friend FriendRequestSent FriendRequestReceived
Limb: Head Torso LeftArm RightArm LeftLeg RightLeg Unknown
LoadCharacterLayeredClothing: Default Disabled Enabled
MessageType: MessageOutput MessageInfo MessageWarning MessageError
NameOcclusion: NoOcclusion EnemyOcclusion OccludeAll
AssetFetchStatus: Success Failure None Loading TimedOut
PathStatus: Success ClosestNoPath ClosestOutOfRange FailStartNotEmpty FailFinishNotEmpty NoPath
PathWaypointAction: Walk Jump Custom
PoseEasingDirection: In Out InOut
PoseEasingStyle: Linear Constant Elastic Cubic Bounce CubicV2
ProximityPromptStyle: Default Custom
ProximityPromptExclusivity: OnePerButton OneGlobally AlwaysShow
TeleportResult: Success Failure GameNotFound GameEnded GameFull Unauthorized Flooded IsTeleporting
TeleportState: RequestedFromServer Started WaitingForServer Failed InProgress
ThreadStatus: Inactive
UserCFrame: Head LeftHand RightHand Floor
AudioFilterType: Peak LowShelf HighShelf Lowpass12dB Lowpass24dB Lowpass48dB Highpass12dB Highpass24dB Highpass48dB Bandpass Notch
AudioSimulationFidelity: None Automatic
`;

export const ENUMS = {};
for (const line of SOURCE.split("\n")) {
	if (!line.trim()) continue;
	const colon = line.indexOf(":");
	const items = {};
	let next = 0;
	for (const token of line.slice(colon + 1).trim().split(/\s+/)) {
		const [name, value] = token.split("=");
		if (value !== undefined) next = Number(value);
		items[name] = next++;
	}
	ENUMS[line.slice(0, colon).trim()] = items;
}
delete ENUMS.ThreadStatus;
// PlatformStanding shares no value with Dead; the running count above cannot express these.
Object.assign(ENUMS.HumanoidStateType, {
	FallingDown: 0, Ragdoll: 1, GettingUp: 2, Jumping: 3, Swimming: 4, Freefall: 5, Flying: 6, Landed: 7, Running: 8,
	RunningNoPhysics: 10, StrafingNoPhysics: 11, Climbing: 12, Seated: 13, PlatformStanding: 14, Dead: 15, Physics: 16, None: 18,
});
