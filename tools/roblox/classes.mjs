// Class table source. One block per class:
//   Name < Parent [abstract] [service] [nocreate]
//   p  Prop:type=default!flags ...      flags: r read-only, x no script access, d deprecated
//   m  Method ...                       (d after "!" marks deprecated)
//   e  Event ...
//   cb Callback ...
// Types: b n i s v3 v2 cf c3 u2 u1 cs ns nr rect font bc pp pcp any E.EnumName @Class
export const SOURCE = `
Instance < - abstract
p Name:s=Instance Archivable:b=true Parent:@Instance ClassName:s!r UniqueId:any!x Capabilities:any!x Sandboxed:b=false
m AddTag HasTag RemoveTag GetTags SetAttribute GetAttribute GetAttributes GetAttributeChangedSignal GetPropertyChangedSignal ClearAllChildren Clone Destroy FindFirstAncestor FindFirstAncestorOfClass FindFirstAncestorWhichIsA FindFirstChild FindFirstChildOfClass FindFirstChildWhichIsA FindFirstDescendant GetActor GetChildren GetDescendants GetFullName GetStyled IsA IsAncestorOf IsDescendantOf IsPropertyModified ResetPropertyToDefault WaitForChild clone!d destroy!d children!d getChildren!d Remove!d remove!d findFirstChild!d isA!d
e AncestryChanged AttributeChanged Changed ChildAdded ChildRemoved DescendantAdded DescendantRemoving Destroying StyledPropertiesChanged childAdded!d

ServiceProvider < Instance abstract nocreate
m FindService GetService
e Close ServiceAdded ServiceRemoving

DataModel < ServiceProvider nocreate
p CreatorId:i=0!r CreatorType:any!r GameId:i=0!r JobId:s!r PlaceId:i=0!r PlaceVersion:i=0!r PrivateServerId:s!r PrivateServerOwnerId:i=0!r Workspace:@Workspace!r MatchmakingType:any!r Environment:any!r
m BindToClose GetJobsInfo GetObjects IsLoaded SetPlaceId SetUniverseId
e GraphicsQualityChangeRequest Loaded

PVInstance < Instance abstract
p Origin:cf!x PivotOffset2:cf!x
m GetPivot PivotTo

BasePart < PVInstance abstract
p Anchored:b=false AssemblyAngularVelocity:v3=0,0,0 AssemblyCenterOfMass:v3=0,0,0!r AssemblyLinearVelocity:v3=0,0,0 AssemblyMass:n=1!r AssemblyRootPart:@BasePart!r AudioCanCollide:b=true BackSurface:E.SurfaceType=Smooth BottomSurface:E.SurfaceType=Smooth BrickColor:bc CanCollide:b=true CanQuery:b=true CanTouch:b=true CastShadow:b=true CenterOfMass:v3=0,0,0!r CFrame:cf CollisionGroup:s=Default CollisionGroupId:i=0!d Color:c3=163,162,165 CurrentPhysicalProperties:pp!r CustomPhysicalProperties:pp EnableFluidForces:b=true ExtentsCFrame:cf!r ExtentsSize:v3=0,0,0!r FrontSurface:E.SurfaceType=Smooth LeftSurface:E.SurfaceType=Smooth LocalTransparencyModifier:n=0 Locked:b=false Mass:n=1!r Massless:b=false Material:E.Material=Plastic MaterialVariant:s Orientation:v3=0,0,0 PivotOffset:cf Position:v3=0,0,0 ReceiveAge:n=0!r Reflectance:n=0 ResizeIncrement:i=1!r RightSurface:E.SurfaceType=Smooth RootPriority:i=0 Rotation:v3=0,0,0 RotVelocity:v3=0,0,0!d Size:v3=4,1.2,2 TopSurface:E.SurfaceType=Smooth Transparency:n=0 Velocity:v3=0,0,0!d Friction:n=0.3!d Elasticity:n=0.5!d brickColor:bc!d
m AngularAccelerationToTorque ApplyAngularImpulse ApplyImpulse ApplyImpulseAtPosition BreakJoints!d CanCollideWith CanSetNetworkOwnership GetClosestPointOnSurface GetConnectedParts GetJoints GetMass GetNetworkOwner GetNetworkOwnershipAuto GetNoCollisionConstraints GetRootPart!d GetTouchingParts GetVelocityAtPosition IntersectAsync IsGrounded MakeJoints!d Resize SetNetworkOwner SetNetworkOwnershipAuto SubtractAsync TorqueToAngularAcceleration UnionAsync GetRenderCFrame!d
e Touched TouchEnded LocalSimulationTouched!d OutfitChanged!d

FormFactorPart < BasePart abstract
p FormFactor:any!d
Part < FormFactorPart
p Shape:E.PartType=Block
WedgePart < FormFactorPart
CornerWedgePart < BasePart
SpawnLocation < Part
p AllowTeamChangeOnTouch:b=false Duration:i=10 Enabled:b=true Neutral:b=true TeamColor:bc
Seat < Part
p Disabled:b=false Occupant:@Humanoid!r
m Sit
TrussPart < BasePart
p Style:any
TriangleMeshPart < BasePart abstract
p CollisionFidelity:E.CollisionFidelity=Default MeshSize:v3=0,0,0!r
MeshPart < TriangleMeshPart
p DoubleSided:b=false MeshId:s!r MeshContent:any!r RenderFidelity:E.RenderFidelity=Automatic TextureID:s TextureContent:any HasJointOffset:b=false!r HasSkinnedMesh:b=false!r JointOffset:v3=0,0,0!r
m ApplyMesh
PartOperation < TriangleMeshPart abstract
p RenderFidelity:E.RenderFidelity=Automatic SmoothingAngle:n=0 TriangleCount:i=0!r UsePartColor:b=false
m SubstituteGeometry
UnionOperation < PartOperation
Terrain < BasePart nocreate
p Decoration:b=false!x GrassLength:n=0.7 WaterColor:c3=12,84,92 WaterReflectance:n=1 WaterTransparency:n=0.3 WaterWaveSize:n=0.15 WaterWaveSpeed:n=10 MaterialColors:any!x MaxExtents:any!r
m Clear FillBlock FillBall FillCylinder FillRegion FillWedge ReadVoxels WriteVoxels GetMaterialColor SetMaterialColor CellCenterToWorld WorldToCell

Model < PVInstance
p LevelOfDetail:any!x ModelStreamingMode:E.ModelStreamingMode=Default PrimaryPart:@BasePart WorldPivot:cf Scale:n=1!x
m AddPersistentPlayer BreakJoints!d GetBoundingBox GetExtentsSize GetPersistentPlayers GetScale MakeJoints!d MoveTo RemovePersistentPlayer ScaleTo TranslateBy GetModelCFrame!d SetPrimaryPartCFrame!d GetPrimaryPartCFrame!d
Actor < Model
m BindToMessage BindToMessageParallel SendMessage
Folder < Instance
Configuration < Instance
WorldRoot < Model abstract
m ArePartsTouchingOthers Blockcast BulkMoveTo GetPartBoundsInBox GetPartBoundsInRadius GetPartsInPart IKMoveTo Raycast Shapecast Spherecast FindPartOnRay!d FindPartOnRayWithIgnoreList!d FindPartOnRayWithWhitelist!d FindPartsInRegion3!d StepPhysics
Workspace < WorldRoot service
p AirDensity:n=0.0012 AirTurbulenceIntensity:n=0 AllowThirdPartySales:b=false AuthorityMode:any ClientAnimatorThrottling:any CurrentCamera:@Camera DistributedGameTime:n=0 FallenPartsDestroyHeight:n=-500 FallHeightEnabled:b=true GlobalWind:v3=0,0,0 Gravity:n=196.2 InsertPoint:v3=0,0,0 Retargeting:any StreamingEnabled:b=true StreamingIntegrityMode:any StreamingMinRadius:i=64 StreamingTargetRadius:i=1024 StreamOutBehavior:any Terrain:@Terrain!r SignalBehavior:E.SignalBehavior=Default!x FilteringEnabled:b=true!d TouchesUseCollisionGroups:b=false!x
m GetNumAwakeParts GetPhysicsThrottling GetRealPhysicsFPS GetServerTimeNow JoinToOutsiders UnjoinFromOutsiders PGSIsEnabled
e PersistentLoaded
WorldModel < WorldRoot

Camera < PVInstance
p CameraSubject:@Instance CameraType:E.CameraType=Fixed CFrame:cf=0,20,20 CoordinateFrame:cf!d DiagonalFieldOfView:n=88.9 FieldOfView:n=70 FieldOfViewMode:E.FieldOfViewMode=Vertical Focus:cf HeadLocked:b=true HeadScale:n=1 MaxAxisFieldOfView:n=70 NearPlaneZ:n=-0.1!r OrthographicMode:E.OrthographicMode=Automatic OrthographicSize:n=20 ProjectionType:E.ProjectionType=Perspective ViewportSize:v2=1,1!r ViewStretch:n=1 VRTiltAndRollEnabled:b=false
m GetLargestCutoffDistance GetPartsObscuringTarget GetRenderCFrame GetRoll ScreenPointToRay SetRoll ViewportPointToRay WorldToScreenPoint WorldToViewportPoint ZoomToExtents Interpolate!d
e InterpolationFinished!d FirstPersonTransition

Attachment < Instance
p Axis:v3=1,0,0 CFrame:cf Orientation:v3=0,0,0 Position:v3=0,0,0 SecondaryAxis:v3=0,1,0 Visible:b=false WorldAxis:v3=1,0,0 WorldCFrame:cf WorldOrientation:v3=0,0,0 WorldPosition:v3=0,0,0 WorldSecondaryAxis:v3=0,1,0 Rotation:v3=0,0,0!d WorldRotation:v3=0,0,0!d
m GetConstraints
Bone < Attachment
p Transform:cf TransformedCFrame:cf!r TransformedWorldCFrame:cf!r
Beam < Instance
p Attachment0:@Attachment Attachment1:@Attachment Brightness:n=1 Color:cs=255,255,255 CurveSize0:n=0 CurveSize1:n=0 Enabled:b=true FaceCamera:b=false LightEmission:n=0 LightInfluence:n=0 LocalTransparencyModifier:n=0 Segments:i=10 Texture:s TextureContent:any TextureLength:n=1 TextureMode:E.TextureMode=Stretch TextureSpeed:n=1 Transparency:ns=0.5 Width0:n=1 Width1:n=1 ZOffset:n=0
m SetTextureOffset
Trail < Instance
p Attachment0:@Attachment Attachment1:@Attachment Brightness:n=1 Color:cs=255,255,255 Enabled:b=true FaceCamera:b=false Lifetime:n=2 LightEmission:n=0 LightInfluence:n=0 LocalTransparencyModifier:n=0 MaxLength:n=0 MinLength:n=0.1 Texture:s TextureContent:any TextureLength:n=1 TextureMode:E.TextureMode=Stretch Transparency:ns=0.5 WidthScale:ns=1
m Clear
ParticleEmitter < Instance
p Acceleration:v3=0,0,0 Brightness:n=1 Color:cs=255,255,255 Drag:n=0 EmissionDirection:E.NormalId=Top Enabled:b=true FlipbookBlendFrames:b=false FlipbookFramerate:nr=1 FlipbookIncompatible:s FlipbookLayout:E.ParticleFlipbookLayout=None FlipbookMode:E.ParticleFlipbookMode=Loop FlipbookSizeX:i=1 FlipbookSizeY:i=1 FlipbookStartRandom:b=false Lifetime:nr=5,10 LightEmission:n=0 LightInfluence:n=0 LocalTransparencyModifier:n=0 LockedToPart:b=false Orientation:E.ParticleOrientation=FacingCamera Rate:n=20 Rotation:nr=0 RotSpeed:nr=0 Shape:E.ParticleEmitterShape=Box ShapeInOut:E.ParticleEmitterShapeInOut=Outward ShapePartial:n=1 ShapeStyle:E.ParticleEmitterShapeStyle=Volume Size:ns=1 Speed:nr=5 SpreadAngle:v2=0,0 Squash:ns=0 Texture:s=rbxasset://textures/particles/sparkles_main.dds TextureContent:any TimeScale:n=1 Transparency:ns=0 VelocityInheritance:n=0 VelocitySpread:n=0!d WindAffectsDrag:b=false ZOffset:n=0
m Clear Emit
Smoke < Instance
p Color:c3=255,255,255 Enabled:b=true Opacity:n=0.5 RiseVelocity:n=1 Size:n=1 TimeScale:n=1 LocalTransparencyModifier:n=0
Fire < Instance
p Color:c3=236,139,70 Enabled:b=true Heat:n=9 SecondaryColor:c3=139,80,55 Size:n=5 TimeScale:n=1 LocalTransparencyModifier:n=0
Sparkles < Instance
p SparkleColor:c3=144,25,255 Enabled:b=true TimeScale:n=1 LocalTransparencyModifier:n=0
Light < Instance abstract
p Brightness:n=1 Color:c3=255,255,255 Enabled:b=true Shadows:b=false
PointLight < Light
p Range:n=8
SpotLight < Light
p Angle:n=90 Face:E.NormalId=Front Range:n=16
SurfaceLight < Light
p Angle:n=90 Face:E.NormalId=Front Range:n=16

JointInstance < Instance abstract
p Active:b=false!r C0:cf C1:cf Enabled:b=true Part0:@BasePart Part1:@BasePart
Weld < JointInstance
Snap < JointInstance
Motor < JointInstance
p CurrentAngle:n=0 DesiredAngle:n=0 MaxVelocity:n=0
m SetDesiredAngle
Motor6D < Motor
p ChildName:s!r ParentName:s!r Transform:cf
WeldConstraint < Instance
p Active:b=false!r Enabled:b=true Part0:@BasePart Part1:@BasePart
NoCollisionConstraint < Instance
p Enabled:b=true Part0:@BasePart Part1:@BasePart
Constraint < Instance abstract
p Active:b=false!r Attachment0:@Attachment Attachment1:@Attachment Color:bc Enabled:b=true Visible:b=false
AlignPosition < Constraint
p ApplyAtCenterOfMass:b=false ForceLimitMode:any ForceRelativeTo:any MaxAxesForce:v3=0,0,0 MaxForce:n=10000 MaxVelocity:n=inf Mode:any Position:v3=0,0,0 ReactionForceEnabled:b=false Responsiveness:n=10 RigidityEnabled:b=false
AlignOrientation < Constraint
p AlignType:any CFrame:cf LookAtPosition:v3=0,0,0 MaxAngularVelocity:n=inf MaxTorque:n=10000 Mode:any PrimaryAxis:v3=1,0,0 PrimaryAxisOnly:b=false ReactionTorqueEnabled:b=false Responsiveness:n=10 RigidityEnabled:b=false SecondaryAxis:v3=0,1,0
LinearVelocity < Constraint
p ForceLimitMode:any ForceLimitsEnabled:b=true LineDirection:v3=1,0,0 LineVelocity:n=0 MaxAxesForce:v3=0,0,0 MaxForce:n=0 PlaneVelocity:v2=0,0 PrimaryTangentAxis:v3=1,0,0 RelativeTo:E.ActuatorRelativeTo=World SecondaryTangentAxis:v3=0,1,0 VectorVelocity:v3=0,0,0 VelocityConstraintMode:any
AngularVelocity < Constraint
p AngularVelocity:v3=0,0,0 MaxTorque:n=0 ReactionTorqueEnabled:b=false RelativeTo:E.ActuatorRelativeTo=World
VectorForce < Constraint
p ApplyAtCenterOfMass:b=false Force:v3=1000,0,0 RelativeTo:E.ActuatorRelativeTo=Attachment0

Humanoid < Instance
p AutoJumpEnabled:b=true AutomaticScalingEnabled:b=true AutoRotate:b=true BreakJointsOnDeath:b=true CameraOffset:v3=0,0,0 DisplayDistanceType:E.HumanoidDisplayDistanceType=Viewer DisplayName:s EvaluateStateMachine:b=true FloorMaterial:E.Material=Air!r Health:n=100 HealthDisplayDistance:n=100 HealthDisplayType:E.HumanoidHealthDisplayType=DisplayWhenDamaged HipHeight:n=0 Jump:b=false JumpHeight:n=7.2 JumpPower:n=50 MaxHealth:n=100 MaxSlopeAngle:n=89 MoveDirection:v3=0,0,0!r NameDisplayDistance:n=100 NameOcclusion:E.NameOcclusion=OccludeAll PlatformStand:b=false RequiresNeck:b=true RigType:E.HumanoidRigType=R6 RootPart:@BasePart!r SeatPart:@BasePart!r Sit:b=false TargetPoint:v3=0,0,0 UseJumpPower:b=true UsesAvatarCollider:b=false WalkSpeed:n=16 WalkToPart:@BasePart WalkToPoint:v3=0,0,0
m AddAccessory ApplyDescriptionAsync ApplyDescription!d BuildRigFromAttachments ChangeState EquipTool GetAccessories GetAppliedDescription GetLimb GetMoveVelocity GetPlayingAnimationTracks!d GetState GetStateEnabled LoadAnimation!d Move MoveTo RemoveAccessories SetStateEnabled TakeDamage UnequipTools
e AnimationPlayed!d ApplyDescriptionFinished Climbing Died FallingDown FreeFalling GettingUp HealthChanged Jumping MoveToFinished PlatformStanding Ragdoll Running Seated StateChanged StateEnabledChanged StatusAdded!d StatusRemoved!d Strafing Swimming Touched
HumanoidDescription < Instance
Animator < Instance
p EvaluationThrottled:b=false!r PreferLodEnabled:b=true RootMotion:cf!r RootMotionWeight:n=0!r
m ApplyJointVelocities GetPlayingAnimationTracks LoadAnimation RegisterEvaluationParallelCallback StepAnimations
e AnimationPlayed
AnimationController < Instance
Animation < Instance
p AnimationId:s
AnimationTrack < Instance nocreate
p Animation:@Animation!r IsPlaying:b=false!r Length:n=0!r Looped:b=false Priority:E.AnimationPriority=Action Speed:n=1!r TimePosition:n=0 WeightCurrent:n=0!r WeightTarget:n=0!r
m AdjustSpeed AdjustWeight GetMarkerReachedSignal GetTimeOfKeyframe Play Stop
e DidLoop Ended KeyframeReached!d Stopped
Accoutrement < Instance
p AttachmentPoint:cf
Accessory < Accoutrement
p AccessoryType:any
Tool < Model
p CanBeDropped:b=true Enabled:b=true Grip:cf ManualActivationOnly:b=false RequiresHandle:b=true ToolTip:s TextureId:s
m Activate Deactivate
e Activated Deactivated Equipped Unequipped
Shirt < Instance
p ShirtTemplate:s Color3:c3=255,255,255
Pants < Instance
p PantsTemplate:s Color3:c3=255,255,255
BodyColors < Instance
p HeadColor3:c3=163,162,165 LeftArmColor3:c3=163,162,165 LeftLegColor3:c3=163,162,165 RightArmColor3:c3=163,162,165 RightLegColor3:c3=163,162,165 TorsoColor3:c3=163,162,165

Highlight < Instance
p Adornee:@Instance DepthMode:E.HighlightDepthMode=AlwaysOnTop Enabled:b=true FillColor:c3=255,0,0 FillTransparency:n=0.5 OutlineColor:c3=255,255,255 OutlineTransparency:n=0
DataModelMesh < Instance abstract
p Offset:v3=0,0,0 Scale:v3=1,1,1 VertexColor:v3=1,1,1
BevelMesh < DataModelMesh abstract
BlockMesh < BevelMesh
CylinderMesh < BevelMesh
FileMesh < DataModelMesh
p MeshId:s TextureId:s
SpecialMesh < FileMesh
p MeshType:E.MeshType=Head
FaceInstance < Instance abstract
p Face:E.NormalId=Front
Decal < FaceInstance
p Color3:c3=255,255,255 LocalTransparencyModifier:n=0 Rotation:n=0 Texture:s TextureContent:any ColorMapContent:any Transparency:n=0 UVOffset:v2=0,0 UVScale:v2=1,1 ZIndex:i=1
Texture < Decal
p OffsetStudsU:n=0 OffsetStudsV:n=0 StudsPerTileU:n=2 StudsPerTileV:n=2
SurfaceAppearance < Instance
p AlphaMode:E.AlphaMode=Overlay Color:c3=255,255,255 ColorMap:s!r MetalnessMap:s!r NormalMap:s!r RoughnessMap:s!r EmissiveStrength:n=0 EmissiveTint:c3=255,255,255
MaterialVariant < Instance
p BaseMaterial:E.Material=Plastic ColorMap:s!x MetalnessMap:s!x NormalMap:s!x RoughnessMap:s!x StudsPerTile:n=10 MaterialPattern:any CustomPhysicalProperties:pp
MaterialService < Instance service
p Use2022Materials:b=true!x
m GetBaseMaterialOverride SetBaseMaterialOverride GetMaterialVariant

GuiBase < Instance abstract
GuiBase2d < GuiBase abstract
p AbsolutePosition:v2=0,0!r AbsoluteRotation:n=0!r AbsoluteSize:v2=0,0!r AutoLocalize:b=true RootLocalizationTable:@LocalizationTable SelectionBehaviorDown:E.SelectionBehavior=Escape SelectionBehaviorLeft:E.SelectionBehavior=Escape SelectionBehaviorRight:E.SelectionBehavior=Escape SelectionBehaviorUp:E.SelectionBehavior=Escape SelectionGroup:b=false Localize:b=true!d
e SelectionChanged
GuiObject < GuiBase2d abstract
p Active:b=false AnchorPoint:v2=0,0 AutomaticSize:E.AutomaticSize=None BackgroundColor3:c3=163,162,165 BackgroundColor:bc!d BackgroundTransparency:n=0 BorderColor3:c3=27,42,53 BorderColor:bc!d BorderMode:E.BorderMode=Outline BorderSizePixel:i=1 ClipsDescendants:b=false Draggable:b=false!d GuiState:E.GuiState=Idle!r InputSink:E.InputSink=None Interactable:b=true LayoutOrder:i=0 NextSelectionDown:@GuiObject NextSelectionLeft:@GuiObject NextSelectionRight:@GuiObject NextSelectionUp:@GuiObject Position:u2=0,0,0,0 Rotation:n=0 Selectable:b=false SelectionImageObject:@GuiObject SelectionOrder:i=0 Size:u2=0,0,0,0 SizeConstraint:E.SizeConstraint=RelativeXY Transparency:n=0!d Visible:b=true ZIndex:i=1
m TweenPosition!d TweenSize!d TweenSizeAndPosition!d
e InputBegan InputChanged InputEnded MouseEnter MouseLeave MouseMoved MouseWheelBackward MouseWheelForward SelectionGained SelectionLost TouchLongPress TouchPan TouchPinch TouchRotate TouchSwipe TouchTap DragBegin!d DragStopped!d
Frame < GuiObject
p Style:E.FrameStyle=Custom
CanvasGroup < GuiObject
p ClipsDescendants:b=true GroupColor3:c3=255,255,255 GroupTransparency:n=0 ResolutionScale:n=1!x
GuiButton < GuiObject abstract
p Active:b=true Selectable:b=true AutoButtonColor:b=true Modal:b=false Selected:b=false Style:E.ButtonStyle=Custom HoverHapticEffect:@HapticEffect PressHapticEffect:@HapticEffect
e Activated MouseButton1Click MouseButton1Down MouseButton1Up MouseButton2Click MouseButton2Down MouseButton2Up SecondaryActivated
GuiLabel < GuiObject abstract
%TEXT ContentText:s!r Font:E.Font=Legacy FontFace:font FontSize:E.FontSize=Size8!d LineHeight:n=1 LocalizedText:s!r MaxVisibleGraphemes:i=-1 OpenTypeFeatures:s OpenTypeFeaturesError:s!r RichText:b=false TextBounds:v2=0,0!r TextColor3:c3=27,42,53 TextColor:bc!d TextDirection:E.TextDirection=Auto TextFits:b=true!r TextScaled:b=false TextSize:n=8 TextStrokeColor3:c3=0,0,0 TextStrokeTransparency:n=1 TextTransparency:n=0 TextWrap:b=false!d TextWrapped:b=false TextXAlignment:E.TextXAlignment=Center TextYAlignment:E.TextYAlignment=Center
%IMAGE ContentImageSize:v2=0,0!r Image:s ImageColor3:c3=255,255,255 ImageContent:any ImageRectOffset:v2=0,0 ImageRectSize:v2=0,0 ImageTransparency:n=0 IsLoaded:b=true!r ResampleMode:E.ResamplerMode=Default ScaleType:E.ScaleType=Stretch SliceCenter:rect SliceScale:n=1 TileSize:u2=1,0,1,0
TextLabel < GuiLabel
p %TEXT Text:s=Label TextTruncate:E.TextTruncate=None
TextButton < GuiButton
p %TEXT Text:s=Button TextTruncate:E.TextTruncate=None
TextBox < GuiObject
p Active:b=true Selectable:b=true ClipsDescendants:b=true %TEXT Text:s=TextBox TextTruncate:E.TextTruncate=None ClearTextOnFocus:b=true CursorPosition:i=1 MultiLine:b=false PlaceholderColor3:c3=178,178,178 PlaceholderText:s SelectionStart:i=-1 ShowNativeInput:b=true TextEditable:b=true TextInputType:E.TextInputType=Default
m CaptureFocus IsFocused ReleaseFocus
e FocusLost Focused ReturnPressedFromOnScreenKeyboard
ImageLabel < GuiLabel
p %IMAGE
ImageButton < GuiButton
p %IMAGE HoverImage:s HoverImageContent:any PressedImage:s PressedImageContent:any
VideoFrame < GuiObject
p IsLoaded:b=false!r Looped:b=false Playing:b=false Resolution:v2=0,0!r TimeLength:n=0!r TimePosition:n=0 Video:s Volume:n=1
m Pause Play
e DidLoop Ended Loaded Paused Played
ViewportFrame < GuiObject
p Ambient:c3=200,200,200 CurrentCamera:@Camera ImageColor3:c3=255,255,255 ImageTransparency:n=0 LightColor:c3=140,140,140 LightDirection:v3=-1,-1,-1
ScrollingFrame < GuiObject
p Active:b=true Selectable:b=true ClipsDescendants:b=true AbsoluteCanvasSize:v2=0,0!r AbsoluteWindowSize:v2=0,0!r AutomaticCanvasSize:E.AutomaticSize=None BottomImage:s BottomImageContent:any CanvasPosition:v2=0,0 CanvasSize:u2=0,0,2,0 ElasticBehavior:E.ElasticBehavior=WhenScrollable HorizontalScrollBarInset:E.ScrollBarInset=None MidImage:s MidImageContent:any ScrollBarImageColor3:c3=255,255,255 ScrollBarImageTransparency:n=0 ScrollBarThickness:i=12 ScrollingDirection:E.ScrollingDirection=XY ScrollingEnabled:b=true TopImage:s TopImageContent:any VerticalScrollBarInset:E.ScrollBarInset=None VerticalScrollBarPosition:E.VerticalScrollBarPosition=Right
m GetScrollVelocity ResetScrollVelocity
LayerCollector < GuiBase2d abstract
p Enabled:b=true ResetOnSpawn:b=true ZIndexBehavior:E.ZIndexBehavior=Global
m GetGuiObjectsAtPosition
GuiMain < LayerCollector abstract
ScreenGui < LayerCollector
p ClipToDeviceSafeArea:b=true DisplayOrder:i=0 IgnoreGuiInset:b=false SafeAreaCompatibility:E.SafeAreaCompatibility=FullscreenExtension ScreenInsets:E.ScreenInsets=CoreUISafeInsets
BillboardGui < LayerCollector
p Active:b=false Adornee:@Instance AlwaysOnTop:b=false Brightness:n=1 ClipsDescendants:b=false CurrentDistance:n=0!r DistanceLowerLimit:n=0 DistanceStep:n=0 DistanceUpperLimit:n=-1 ExtentsOffset:v3=0,0,0 ExtentsOffsetWorldSpace:v3=0,0,0 LightInfluence:n=0 MaxDistance:n=inf PlayerToHideFrom:@Instance Size:u2=0,0,0,0 SizeOffset:v2=0,0 StudsOffset:v3=0,0,0 StudsOffsetWorldSpace:v3=0,0,0
SurfaceGuiBase < LayerCollector abstract
p Active:b=true Adornee:@Instance Face:E.NormalId=Front
SurfaceGui < SurfaceGuiBase
p AlwaysOnTop:b=false Brightness:n=1 CanvasSize:v2=800,600 ClipsDescendants:b=false HorizontalCurvature:n=0 LightInfluence:n=0 MaxDistance:n=1000 PixelsPerStud:n=50 Shape:E.SurfaceGuiShape=Flat SizingMode:E.SurfaceGuiSizingMode=FixedSize ToolPunchThroughDistance:n=0 ZOffset:n=0
Path2D < GuiBase
p Closed:b=false Color3:c3=0,0,0 SelectedControlPoint:i=1 SelectedControlPointData:pcp Thickness:n=1 Visible:b=true ZIndex:i=1
m GetBoundingRect GetControlPoint GetControlPoints GetLength GetMaxControlPoints GetPositionOnCurve GetPositionOnCurveArcLength GetTangentOnCurve GetTangentOnCurveArcLength InsertControlPoint RemoveControlPoint SetControlPoints UpdateControlPoint
e ControlPointChanged

UIBase < Instance abstract
UIComponent < UIBase abstract
UICorner < UIComponent
p CornerRadius:u1=0,8 BottomLeftRadius:u1=0,8 BottomRightRadius:u1=0,8 TopLeftRadius:u1=0,8 TopRightRadius:u1=0,8
UIGradient < UIComponent
p Color:cs=255,255,255 Enabled:b=true Offset:v2=0,0 Rotation:n=0 Scale:n=1 TileMode:E.GradientTileMode=Clamp Transparency:ns=0 Type:E.GradientType=Linear
UIPadding < UIComponent
p PaddingBottom:u1=0,0 PaddingLeft:u1=0,0 PaddingRight:u1=0,0 PaddingTop:u1=0,0
UIScale < UIComponent
p Scale:n=1
UIStroke < UIComponent
p ApplyStrokeMode:E.ApplyStrokeMode=Contextual BorderOffset:u1=0,0 BorderStrokePosition:E.BorderStrokePosition=Outer Color:c3=0,0,0 Enabled:b=true LineJoinMode:E.LineJoinMode=Round StrokeSizingMode:E.StrokeSizingMode=FixedSize Thickness:n=1 Transparency:n=0 ZIndex:i=1
UIFlexItem < UIComponent
p FlexMode:E.UIFlexMode=None GrowRatio:n=0 ItemLineAlignment:E.ItemLineAlignment=Automatic ShrinkRatio:n=0
UIDragDetector < UIComponent
p ActivatedCursorIcon:s ActivatedCursorIconContent:any BoundingBehavior:E.UIDragDetectorBoundingBehavior=Automatic BoundingUI:@GuiBase2d CursorIcon:s CursorIconContent:any DragAxis:v2=1,0 DragRelativity:E.UIDragDetectorDragRelativity=Absolute DragRotation:n=0 DragSpace:E.UIDragDetectorDragSpace=Parent DragStyle:E.UIDragDetectorDragStyle=TranslatePlane DragUDim2:u2=0,0,0,0 Enabled:b=true MaxDragAngle:n=0 MaxDragTranslation:u2=0,0,0,0 MinDragAngle:n=0 MinDragTranslation:u2=0,0,0,0 ReferenceUIInstance:@GuiObject ResponseStyle:E.UIDragDetectorResponseStyle=Offset SelectionModeDragSpeed:u2=0,300,0,300 SelectionModeRotateSpeed:n=90 UIDragSpeedAxisMapping:E.UIDragSpeedAxisMapping=XY
m AddConstraintFunction GetReferencePosition GetReferenceRotation SetDragStyleFunction
e DragContinue DragEnd DragStart
UIConstraint < UIComponent abstract
UIAspectRatioConstraint < UIConstraint
p AspectRatio:n=1 AspectType:E.AspectType=FitWithinMaxSize DominantAxis:E.DominantAxis=Width
UISizeConstraint < UIConstraint
p MaxSize:v2=inf,inf MinSize:v2=0,0
UITextSizeConstraint < UIConstraint
p MaxTextSize:i=100 MinTextSize:i=1
UILayout < UIComponent abstract
UIGridStyleLayout < UILayout abstract
p AbsoluteContentSize:v2=0,0!r FillDirection:E.FillDirection=Horizontal HorizontalAlignment:E.HorizontalAlignment=Left SortOrder:E.SortOrder=Name VerticalAlignment:E.VerticalAlignment=Top
m ApplyLayout!d SetCustomSortFunction!d
UIListLayout < UIGridStyleLayout
p FillDirection:E.FillDirection=Vertical HorizontalFlex:E.UIFlexAlignment=None ItemLineAlignment:E.ItemLineAlignment=Automatic Padding:u1=0,0 VerticalFlex:E.UIFlexAlignment=None Wraps:b=false
UIGridLayout < UIGridStyleLayout
p AbsoluteCellCount:v2=0,0!r AbsoluteCellSize:v2=0,0!r CellPadding:u2=0,5,0,5 CellSize:u2=0,100,0,100 FillDirectionMaxCells:i=0 StartCorner:any
UITableLayout < UIGridStyleLayout
p FillEmptySpaceColumns:b=false FillEmptySpaceRows:b=false MajorAxis:E.TableMajorAxis=RowMajor Padding:u2=0,0,0,0
UIPageLayout < UIGridStyleLayout
p Animated:b=true Circular:b=false CurrentPage:@GuiObject!r EasingDirection:E.EasingDirection=Out EasingStyle:E.EasingStyle=Back GamepadInputEnabled:b=true Padding:u1=0,0 ScrollWheelInputEnabled:b=true TouchInputEnabled:b=true TweenTime:n=1
m JumpTo JumpToIndex Next Previous
e PageEnter PageLeave Stopped

GuiBase3d < GuiBase abstract
p Color3:c3=13,105,172 Transparency:n=0 Visible:b=true
PVAdornment < GuiBase3d abstract
p Adornee:@Instance
HandleAdornment < PVAdornment abstract
p AdornCullingMode:E.AdornCullingMode=Automatic AlwaysOnTop:b=false CFrame:cf SizeRelativeOffset:v3=0,0,0 ZIndex:i=-1
e MouseButton1Down MouseButton1Up MouseEnter MouseLeave
BoxHandleAdornment < HandleAdornment
p Size:v3=1,1,1
SphereHandleAdornment < HandleAdornment
p Radius:n=1
ConeHandleAdornment < HandleAdornment
p Height:n=2 Hollow:b=false Radius:n=0.5
CylinderHandleAdornment < HandleAdornment
p Angle:n=360 Height:n=1 InnerRadius:n=0 Radius:n=1
LineHandleAdornment < HandleAdornment
p Length:n=5 Thickness:n=1
PyramidHandleAdornment < HandleAdornment
p Height:n=2 Sides:i=4 Size:n=1
ImageHandleAdornment < HandleAdornment
p Image:s Size:v2=1,1
WireframeHandleAdornment < HandleAdornment
p Scale:v3=1,1,1 Thickness:n=1
m AddLine AddLines AddPath AddText Clear
SelectionBox < PVAdornment
p LineThickness:n=0.15 SurfaceColor3:c3=13,105,172 SurfaceTransparency:n=1
SelectionSphere < PVAdornment
p SurfaceColor3:c3=13,105,172 SurfaceTransparency:n=1
Handles < PVAdornment
p Faces:any Style:E.HandlesStyle=Resize
e MouseButton1Down MouseButton1Up MouseDrag MouseEnter MouseLeave

Sound < Instance
p AudioContent:any IsLoaded:b=true!r IsPaused:b=true!r IsPlaying:b=false!r Looped:b=false LoopRegion:nr=0,60000 PlaybackLoudness:n=0!r PlaybackRegion:nr=0,60000 PlaybackRegionsEnabled:b=false PlaybackSpeed:n=1 Playing:b=false PlayOnRemove:b=false RollOffMaxDistance:n=10000 RollOffMinDistance:n=10 RollOffMode:E.RollOffMode=Inverse SoundGroup:@SoundGroup SoundId:s TimeLength:n=0!r TimePosition:n=0 Volume:n=0.5 EmitterSize:n=10!d MaxDistance:n=10000!d MinDistance:n=10!d Pitch:n=1!d
m Pause Play Resume Stop pause!d play!d stop!d
e DidLoop Ended Loaded Paused Played Resumed Stopped
SoundGroup < Instance
p Volume:n=0.5
SoundEffect < Instance abstract
p Enabled:b=true Priority:i=0
ChorusSoundEffect < SoundEffect
p Depth:n=0.15 Mix:n=0.5 Rate:n=0.5
CompressorSoundEffect < SoundEffect
p Attack:n=0.1 GainMakeup:n=0 Ratio:n=40 Release:n=0.1 SideChain:@Instance Threshold:n=-40
DistortionSoundEffect < SoundEffect
p Level:n=0.75
EchoSoundEffect < SoundEffect
p Delay:n=1 DryLevel:n=0 Feedback:n=0.5 WetLevel:n=0
EqualizerSoundEffect < SoundEffect
p HighGain:n=0 LowGain:n=-20 MidGain:n=-10
FlangeSoundEffect < SoundEffect
p Depth:n=0.45 Mix:n=0.85 Rate:n=5
PitchShiftSoundEffect < SoundEffect
p Octave:n=1.25
ReverbSoundEffect < SoundEffect
p DecayTime:n=1.5 Density:n=1 Diffusion:n=1 DryLevel:n=-6 WetLevel:n=0
TremoloSoundEffect < SoundEffect
p Depth:n=1 Duty:n=0.5 Frequency:n=5
Wire < Instance
p Connected:b=false!r SourceInstance:@Instance SourceName:s=Output TargetInstance:@Instance TargetName:s=Input
AudioPlayer < Instance
p Asset:s AssetId:s!d AudioContent:any AutoLoad:b=true AutoPlay:b=false IsPlaying:b=false!r IsReady:b=true!r Looped:b=false LoopRegion:nr=0,60000 PlaybackRegion:nr=0,60000 PlaybackSpeed:n=1 TimeLength:n=0!r TimePosition:n=0 Volume:n=1
m Play Stop GetConnectedWires GetInputPins GetOutputPins GetWaveformAsync
e Ended Looped2 WiringChanged
AudioEmitter < Instance
p AudioInteractionGroup:s AcousticSimulationEnabled:b=true SimulationFidelity:E.AudioSimulationFidelity=Automatic
m GetAngleAttenuation SetAngleAttenuation GetDistanceAttenuation SetDistanceAttenuation GetConnectedWires GetAudibilityFor GetInteractingListeners
AudioListener < Instance
p AudioInteractionGroup:s AcousticSimulationEnabled:b=true SimulationFidelity:E.AudioSimulationFidelity=Automatic
m GetAngleAttenuation SetAngleAttenuation GetDistanceAttenuation SetDistanceAttenuation GetConnectedWires GetAudibilityOf GetInteractingEmitters
AudioDeviceOutput < Instance
p Player:@Player
AudioFader < Instance
p Bypass:b=false Volume:n=1
AudioEqualizer < Instance
p Bypass:b=false Editor:b=false!x HighGain:n=0 LowGain:n=0 MidGain:n=0 MidRange:nr=400,4000
AudioReverb < Instance
p Bypass:b=false DecayRatio:n=0.5 DecayTime:n=1.5 Density:n=1 Diffusion:n=1 DryLevel:n=0 EarlyDelayTime:n=0.02 HighCutFrequency:n=20000 LateDelayTime:n=0.04 LowShelfFrequency:n=250 LowShelfGain:n=0 ReferenceFrequency:n=5000 WetLevel:n=-6
AudioFilter < Instance
p Bypass:b=false FilterType:E.AudioFilterType=Peak Frequency:n=2000 Gain:n=0 Q:n=0.707
m GetGainAt
AudioPitchShifter < Instance
p Bypass:b=false Pitch:n=1.25
AudioAnalyzer < Instance
p PeakLevel:n=0!r RmsLevel:n=0!r SpectrumEnabled:b=true
m GetSpectrum

PostEffect < Instance abstract
p Enabled:b=true
BloomEffect < PostEffect
p Intensity:n=0.4 Size:n=24 Threshold:n=0.95
BlurEffect < PostEffect
p Size:n=24
ColorCorrectionEffect < PostEffect
p Brightness:n=0 Contrast:n=0 Saturation:n=0 TintColor:c3=255,255,255
ColorGradingEffect < PostEffect
p TonemapperPreset:any
DepthOfFieldEffect < PostEffect
p FarIntensity:n=0.75 FocusDistance:n=0.05 InFocusRadius:n=10 NearIntensity:n=0.75
SunRaysEffect < PostEffect
p Intensity:n=0.25 Spread:n=1
Atmosphere < Instance
p Color:c3=199,170,107 Decay:c3=92,60,13 Density:n=0.395 Glare:n=0 Haze:n=0 Offset:n=0
Sky < Instance
p CelestialBodiesShown:b=true MoonAngularSize:n=11 MoonTextureId:s SkyboxBk:s SkyboxDn:s SkyboxFt:s SkyboxLf:s SkyboxRt:s SkyboxUp:s SkyboxOrientation:v3=0,0,0 StarCount:i=3000 SunAngularSize:n=21 SunTextureId:s
Clouds < Instance
p Color:c3=255,255,255 Cover:n=0.5 Density:n=0.7 Enabled:b=true
Lighting < Instance service
p Ambient:c3=0,0,0 Brightness:n=2 ClockTime:n=14 ColorShift_Bottom:c3=0,0,0 ColorShift_Top:c3=0,0,0 EnvironmentDiffuseScale:n=0 EnvironmentSpecularScale:n=0 ExposureCompensation:n=0 FogColor:c3=192,192,192 FogEnd:n=100000 FogStart:n=0 GeographicLatitude:n=41.733 GlobalShadows:b=true LightingStyle:E.LightingStyle=Realistic OutdoorAmbient:c3=127,127,127 PrioritizeLightingQuality:b=true ShadowSoftness:n=0.2 Technology:E.Technology=ShadowMap!x ExtendLightRangeTo120:any!x TimeOfDay:s=14:00:00 Outlines:b=false!d ShadowColor:c3=178,178,183!d
m GetMinutesAfterMidnight GetMoonDirection GetMoonPhase GetSunDirection SetMinutesAfterMidnight
e LightingChanged

BaseRemoteEvent < Instance abstract
RemoteEvent < BaseRemoteEvent
m FireAllClients FireClient FireServer
e OnClientEvent OnServerEvent
UnreliableRemoteEvent < BaseRemoteEvent
m FireAllClients FireClient FireServer
e OnClientEvent OnServerEvent
RemoteFunction < Instance
m InvokeClient InvokeServer
cb OnClientInvoke OnServerInvoke
BindableEvent < Instance
m Fire
e Event
BindableFunction < Instance
m Invoke
cb OnInvoke

ValueBase < Instance abstract
BoolValue < ValueBase
p Value:b=false
IntValue < ValueBase
p Value:i=0
NumberValue < ValueBase
p Value:n=0
StringValue < ValueBase
p Value:s
ObjectValue < ValueBase
p Value:@Instance
Vector3Value < ValueBase
p Value:v3=0,0,0
CFrameValue < ValueBase
p Value:cf
Color3Value < ValueBase
p Value:c3=0,0,0
BrickColorValue < ValueBase
p Value:bc
RayValue < ValueBase
p Value:any

LuaSourceContainer < Instance abstract
BaseScript < LuaSourceContainer abstract
p Enabled:b=true Disabled:b=false RunContext:E.RunContext=Legacy!x LinkedSource:s!x
Script < BaseScript
p Source:s!x
LocalScript < Script
ModuleScript < LuaSourceContainer
p Source:s!x LinkedSource:s!x
LocalizationTable < Instance

InputObject < Instance nocreate
p Delta:v3=0,0,0 KeyCode:E.KeyCode=Unknown Position:v3=0,0,0 UserInputState:E.UserInputState=None UserInputType:E.UserInputType=None
m IsModifierKeyDown
TweenBase < Instance abstract
p PlaybackState:E.PlaybackState=Begin!r
m Cancel Pause Play
e Completed
Tween < TweenBase nocreate
p Instance:@Instance!r TweenInfo:any!r
HapticEffect < Instance
p Looped:b=false Position:v3=0,0,0 Radius:n=3 Type:E.HapticEffectType=Custom
m GetWaveformKeys Play SetWaveformKeys Stop
e Ended
ProximityPrompt < Instance
p ActionText:s=Interact AutoLocalize:b=true ClickablePrompt:b=true Enabled:b=true Exclusivity:E.ProximityPromptExclusivity=OnePerButton GamepadKeyCode:E.KeyCode=ButtonX HoldDuration:n=0 KeyboardKeyCode:E.KeyCode=E MaxActivationDistance:n=10 ObjectText:s RequiresLineOfSight:b=true RootLocalizationTable:@LocalizationTable Style:E.ProximityPromptStyle=Default UIOffset:v2=0,0
m InputHoldBegin InputHoldEnd
e PromptButtonHoldBegan PromptButtonHoldEnded PromptHidden PromptShown TriggerEnded Triggered
ClickDetector < Instance
p CursorIcon:s MaxActivationDistance:n=32
e MouseClick MouseHoverEnter MouseHoverLeave RightMouseClick
Explosion < Instance
p BlastPressure:n=500000 BlastRadius:n=4 DestroyJointRadiusPercent:n=1 ExplosionType:E.ExplosionType=Craters LocalTransparencyModifier:n=0 Position:v3=0,0,0 TimeScale:n=1 Visible:b=true
e Hit

Player < Instance nocreate
p AccountAge:i=1000!r AutoJumpEnabled:b=true CameraMaxZoomDistance:n=128 CameraMinZoomDistance:n=0.5 CameraMode:E.CameraMode=Classic CanLoadCharacterAppearance:b=true Character:@Model CharacterAppearanceId:i=0 DevCameraOcclusionMode:any DevComputerCameraMode:E.DevComputerCameraMovementMode=UserChoice DevComputerMovementMode:E.DevComputerMovementMode=UserChoice DevEnableMouseLock:b=true DevTouchCameraMode:E.DevTouchCameraMovementMode=UserChoice DevTouchMovementMode:E.DevTouchMovementMode=UserChoice DisplayName:s FollowUserId:i=0!r GameplayPaused:b=false!r HasVerifiedBadge:b=false HealthDisplayDistance:n=100 LocaleId:s=en-us!r MembershipType:E.MembershipType=None!r NameDisplayDistance:n=100 Neutral:b=true ReplicationFocus:@Instance RespawnLocation:@SpawnLocation Team:@Team TeamColor:bc UserId:i=0
m AddReplicationFocus ClearCharacterAppearance DistanceFromCharacter GetFriendsOnlineAsync GetFriendsOnline!d GetJoinData GetMouse GetNetworkPing GetRankInGroupAsync GetRankInGroup!d GetRoleInGroupAsync HasAppearanceLoaded IsFriendsWithAsync IsFriendsWith!d IsInGroupAsync IsInGroup!d IsVerified Kick LoadCharacterAsync LoadCharacter!d Move RemoveReplicationFocus RequestStreamAroundAsync
e CharacterAdded CharacterAppearanceLoaded CharacterRemoving Chatted Idled OnTeleport
PlayerScripts < Instance nocreate
m GetComputerCameraMovementModes GetComputerMovementModes GetTouchCameraMovementModes GetTouchMovementModes
PlayerGui < Instance nocreate
p CurrentScreenOrientation:E.ScreenOrientation=LandscapeSensor!r ScreenOrientation:E.ScreenOrientation=LandscapeSensor SelectionImageObject:@GuiObject
m GetGuiObjectsAtPosition GetTopbarTransparency!d SetTopbarTransparency!d
e TopbarTransparencyChangedSignal!d
Backpack < Instance nocreate
Mouse < Instance nocreate
p Hit:cf!r Icon:s Origin:cf!r Target:@BasePart!r TargetFilter:@Instance TargetSurface:E.NormalId=Front!r UnitRay:any!r ViewSizeX:i=0!r ViewSizeY:i=0!r X:i=0!r Y:i=0!r
e Button1Down Button1Up Button2Down Button2Up Idle Move WheelBackward WheelForward KeyDown!d KeyUp!d
Team < Instance
p AutoAssignable:b=true TeamColor:bc
m GetPlayers
e PlayerAdded PlayerRemoved

Players < Instance service
p BanningEnabled:b=true BubbleChat:b=true!r CharacterAutoLoads:b=true ClassicChat:b=true!r LocalPlayer:@Player!r MaxPlayers:i=8!r NumPlayers:i=0!d PreferredPlayers:i=8!r RespawnTime:n=5 UseStrafingAnimations:b=false
m BanAsync CreateHumanoidModelFromDescriptionAsync CreateHumanoidModelFromUserIdAsync GetCharacterAppearanceInfoAsync GetFriendsAsync GetHumanoidDescriptionFromUserIdAsync GetHumanoidDescriptionFromUserId!d GetNameFromUserIdAsync GetPlayerByUserId GetPlayerFromCharacter GetPlayers GetUserIdFromNameAsync GetUserThumbnailAsync UnbanAsync
e PlayerAdded PlayerMembershipChanged PlayerRemoving
RunService < Instance service
p RunState:any!r
m BindToRenderStep BindToSimulation GetPredictionStatus IsClient IsEdit IsResimulating IsRunMode IsRunning IsServer IsStudio Pause Run SetPredictionMode Stop UnbindFromRenderStep
e Heartbeat PostSimulation PreAnimation PreRender PreSimulation RenderStepped Stepped Misprediction Rollback
TweenService < Instance service
m Create GetValue SmoothDamp
UserInputService < Instance service
p AccelerometerEnabled:b=false!r GamepadEnabled:b=false!r GyroscopeEnabled:b=false!r KeyboardEnabled:b=true!r ModalEnabled:b=false!d MouseBehavior:E.MouseBehavior=Default MouseDeltaSensitivity:n=1 MouseEnabled:b=true!r MouseIcon:s MouseIconContent:any MouseIconEnabled:b=true OnScreenKeyboardPosition:v2=0,0!r OnScreenKeyboardSize:v2=0,0!r OnScreenKeyboardVisible:b=false!r PreferredInput:E.PreferredInput=KeyboardAndMouse!r TouchEnabled:b=false!r TouchScreenEnabled:b=false!r VREnabled:b=false!d
m CreateVirtualInput GamepadSupports GetConnectedGamepads GetDeviceAcceleration GetDeviceGravity GetDeviceRotation GetFocusedTextBox GetGamepadConnected GetGamepadState GetImageForKeyCode GetKeysPressed GetLastInputType GetMouseButtonsPressed GetMouseDelta GetMouseLocation GetNavigationGamepads GetStringForKeyCode GetSupportedGamepadKeyCodes IsGamepadButtonDown IsKeyDown IsMouseButtonPressed IsNavigationGamepad SetNavigationGamepad
e DeviceAccelerationChanged DeviceGravityChanged DeviceRotationChanged GamepadConnected GamepadDisconnected InputBegan InputChanged InputEnded JumpRequest LastInputTypeChanged PointerAction TextBoxFocusReleased TextBoxFocused TouchDrag TouchEnded TouchLongPress TouchMoved TouchPan TouchPinch TouchRotate TouchStarted TouchSwipe TouchTap TouchTapInWorld WindowFocusReleased WindowFocused
ContextActionService < Instance service
m BindAction BindActionAtPriority BindActivate GetAllBoundActionInfo GetBoundActionInfo GetButton GetCurrentLocalToolIcon SetDescription SetImage SetPosition SetTitle UnbindAction UnbindActivate UnbindAllActions
e LocalToolEquipped LocalToolUnequipped
GuiService < Instance service
p AutoSelectGuiEnabled:b=true CoreGuiNavigationEnabled:b=true GuiNavigationEnabled:b=true IsModalDialog:b=false!d MenuIsOpen:b=false!r PreferredTextSize:E.PreferredTextSize=Medium!r PreferredTransparency:n=1!r ReducedMotionEnabled:b=false!r SelectedObject:@GuiObject TopbarInset:rect!r TouchControlsEnabled:b=true ViewportDisplaySize:E.DisplaySize=Large!r
m AddSelectionParent!d AddSelectionTuple!d CloseInspectMenu DismissNotification GetEmotesMenuOpen GetGameplayPausedNotificationEnabled GetGuiInset GetInsetArea GetInspectMenuEnabled InspectPlayerFromHumanoidDescription InspectPlayerFromUserId IsTenFootInterface RemoveSelectionGroup!d Select SendNotification SetEmotesMenuOpen SetGameplayPausedNotificationEnabled SetInspectMenuEnabled
e MenuClosed MenuOpened
BasePlayerGui < Instance abstract nocreate
StarterGui < Instance service
p ResetPlayerGuiOnSpawn:b=true!d ScreenOrientation:E.ScreenOrientation=LandscapeSensor ShowDevelopmentGui:b=true VirtualCursorMode:any!x RtlTextSupport:any!x ProcessUserInput:b=false!x
m GetCore GetCoreGuiEnabled SetCore SetCoreGuiEnabled
StarterPlayer < Instance service
p AutoJumpEnabled:b=true CameraMaxZoomDistance:n=128 CameraMinZoomDistance:n=0.5 CameraMode:E.CameraMode=Classic CharacterJumpHeight:n=7.2 CharacterJumpPower:n=50 CharacterMaxSlopeAngle:n=89 CharacterUseJumpPower:b=false CharacterWalkSpeed:n=16 DevCameraOcclusionMode:any DevComputerCameraMovementMode:E.DevComputerCameraMovementMode=UserChoice DevComputerMovementMode:E.DevComputerMovementMode=UserChoice DevTouchCameraMovementMode:E.DevTouchCameraMovementMode=UserChoice DevTouchMovementMode:E.DevTouchMovementMode=UserChoice EnableMouseLockOption:b=true HealthDisplayDistance:n=100 LoadCharacterAppearance:b=true NameDisplayDistance:n=100 UserEmotesEnabled:b=true
StarterPlayerScripts < Instance nocreate
StarterCharacterScripts < StarterPlayerScripts nocreate
StarterPack < Instance service
ReplicatedStorage < Instance service
ReplicatedFirst < Instance service
m RemoveDefaultLoadingScreen
ServerStorage < Instance service
ServerScriptService < Instance service
p LoadStringEnabled:b=false!x
HapticService < Instance service
m GetMotor IsMotorSupported IsVibrationSupported SetMotor
SoundService < Instance service
p AcousticSimulationEnabled:b=false AmbientReverb:E.ReverbType=NoReverb DefaultListenerLocation:E.ListenerLocation=Default DistanceFactor:n=3.33 DopplerScale:n=1 ListenerCFrame:cf ListenerObject:@Instance ListenerType:E.ListenerType=Camera RespectFilteringEnabled:b=false RolloffScale:n=1 VolumetricAudio:E.VolumetricAudio=Automatic!x
m GetListener GetMixerTime PlayLocalSound SetListener
Debris < Instance service
p MaxItems:i=1000!d
m AddItem
CollectionService < Instance service
m AddTag GetAllTags GetInstanceAddedSignal GetInstanceRemovedSignal GetTagged GetTags HasTag RemoveTag
e TagAdded TagRemoved
HttpService < Instance service
p HttpEnabled:b=false!x
m GenerateGUID GetAsync JSONDecode JSONEncode PostAsync RequestAsync UrlEncode
TextService < Instance service
m FilterAndTranslateStringAsync FilterStringAsync GetFamilyInfoAsync GetTextBoundsAsync GetTextSize GetTextSizeOffsetAsync
GetTextBoundsParams < Instance
p Font:font RichText:b=false Size:n=20 Text:s Width:n=0
TextChatService < Instance service
p ChatTranslationEnabled:b=true!x ChatVersion:E.ChatVersion=TextChatService!x CreateDefaultCommands:b=true!x CreateDefaultTextChannels:b=true!x
m CanUserChatAsync CanUsersChatAsync CanUsersDirectChatAsync DisplayBubble
e BubbleDisplayed MessageReceived SendingMessage
cb OnBubbleAdded OnChatWindowAdded OnIncomingMessage
DataStoreService < Instance service
p AutomaticRetry:b=true!x
m GetDataStore GetGlobalDataStore GetOrderedDataStore GetRequestBudgetForRequestType ListDataStoresAsync SetRateLimitForRequestType
GlobalDataStore < Instance nocreate
m BatchGetAsync GetAsync IncrementAsync OnUpdate!d RemoveAsync SetAsync UpdateAsync
DataStore < GlobalDataStore nocreate
m GetVersionAsync GetVersionAtTimeAsync ListKeysAsync ListVersionsAsync RemoveVersionAsync
OrderedDataStore < GlobalDataStore nocreate
m GetSortedAsync
Pages < Instance nocreate
p IsFinished:b=false!r
m AdvanceToNextPageAsync GetCurrentPage
DataStorePages < Pages nocreate
FriendPages < Pages nocreate
DataStoreKeyInfo < Instance nocreate
p CreatedTime:i=0!r UpdatedTime:i=0!r Version:s!r
m GetMetadata GetUserIds
DataStoreSetOptions < Instance
m GetMetadata SetMetadata
DataStoreIncrementOptions < Instance
m GetMetadata SetMetadata
DataStoreGetOptions < Instance
p UseCache:b=true
DataStoreOptions < Instance
p AllScopes:b=false
m SetExperimentalFeatures
MarketplaceService < Instance service
m BindReceiptHandler GetDeveloperProductsAsync GetProductInfoAsync GetProductInfo!d GetUserSubscriptionStatusAsync PlayerOwnsAssetAsync PlayerOwnsAsset!d PlayerOwnsBundleAsync PromptBulkPurchase PromptBundlePurchase PromptGamePassPurchase PromptPremiumPurchase PromptProductPurchase PromptPurchase PromptSubscriptionPurchase UserOwnsGamePassAsync GetUsersPriceLevelsAsync OpenShop
e PromptBulkPurchaseFinished PromptBundlePurchaseFinished PromptGamePassPurchaseFinished PromptPremiumPurchaseFinished PromptProductPurchaseFinished PromptPurchaseFinished PromptSubscriptionPurchaseFinished
cb ProcessReceipt
SocialService < Instance service
m CanSendGameInviteAsync HideSelfView PromptGameInvite PromptPhoneBook ShowSelfView GetExperienceEventAsync PromptRsvpToEventAsync
e CallInviteStateChanged GameInvitePromptClosed PhoneBookPromptClosed ShareSheetClosed
ExperienceInviteOptions < Instance
p InviteMessageId:s InviteUser:i=0 LaunchData:s PromptMessage:s
BadgeService < Instance service
m AwardBadgeAsync AwardBadge!d CheckUserBadgesAsync GetBadgeInfoAsync UserHasBadgeAsync
TeleportService < Instance service
m GetArrivingTeleportGui GetLocalPlayerTeleportData GetPlayerPlaceInstanceAsync GetTeleportSetting ReserveServerAsync ReserveServer!d SetTeleportGui SetTeleportSetting Teleport TeleportAsync TeleportPartyAsync TeleportToPlaceInstance TeleportToPrivateServer
e LocalPlayerArrivedFromTeleport TeleportInitFailed
TeleportOptions < Instance
p ReservedServerAccessCode:s ServerInstanceId:s ShouldReserveServer:b=false
m GetTeleportData SetTeleportData
PhysicsService < Instance service
m CollisionGroupSetCollidable CollisionGroupsAreCollidable GetMaxCollisionGroups GetRegisteredCollisionGroups IsCollisionGroupRegistered RegisterCollisionGroup RenameCollisionGroup UnregisterCollisionGroup
MemoryStoreService < Instance service
m GetHashMap GetQueue GetSortedMap
MemoryStoreSortedMap < Instance nocreate
m GetAsync GetRangeAsync GetSizeAsync RemoveAsync SetAsync UpdateAsync
MemoryStoreHashMap < Instance nocreate
m GetAsync ListItemsAsync RemoveAsync SetAsync UpdateAsync
MemoryStoreQueue < Instance nocreate
m AddAsync GetSizeAsync ReadAsync RemoveAsync
MessagingService < Instance service
m PublishAsync SubscribeAsync
ContentProvider < Instance service
p BaseUrl:s!r RequestQueueSize:i=0!r
m GetAssetFetchStatus GetAssetFetchStatusChangedSignal PreloadAsync
Teams < Instance service
m GetTeams
VRService < Instance service
p VREnabled:b=false!r AutomaticScaling:any GuiInputUserCFrame:E.UserCFrame=Head VRDeviceType:any!r
m GetUserCFrame GetUserCFrameEnabled RecenterUserHeadCFrame RequestNavigation SetTouchpadMode
e NavigationRequested UserCFrameChanged UserCFrameEnabled
Stats < Instance service
p DataReceiveKbps:n=0!r DataSendKbps:n=0!r FrameTime:n=0!r HeartbeatTime:n=0.016!r HeartbeatTimeMs:n=16!r InstanceCount:i=0!r PhysicsStepTime:n=0!r PrimitivesCount:i=0!r RenderCPUFrameTime:n=0!r RenderGPUFrameTime:n=0!r SceneDrawcallCount:i=0!r SceneTriangleCount:i=0!r
m GetTotalMemoryUsageMb GetMemoryUsageMbForTag
LocalizationService < Instance service
p RobloxLocaleId:s=en-us!r SystemLocaleId:s=en-us!r
m GetCountryRegionForPlayerAsync GetTranslatorForPlayer GetTranslatorForPlayerAsync
PolicyService < Instance service
m CanViewBrandProjectAsync GetPolicyInfoForPlayerAsync
AnalyticsService < Instance service
m LogCustomEvent LogEconomyEvent LogFunnelStepEvent LogOnboardingFunnelStepEvent LogProgressionCompleteEvent LogProgressionEvent LogProgressionFailEvent LogProgressionStartEvent
LogService < Instance service
m GetLogHistory ClearOutput
e MessageOut
ScriptContext < Instance service
e Error
GroupService < Instance service
m GetAlliesAsync GetEnemiesAsync GetGroupInfoAsync GetGroupsAsync PromptJoinAsync
UserService < Instance service
m GetUserInfosByUserIdsAsync
PathfindingService < Instance service
m CreatePath FindPathAsync!d
Path < Instance nocreate
p Status:E.PathStatus=NoPath!r
m CheckOcclusionAsync ComputeAsync GetWaypoints
e Blocked Unblocked
KeyframeSequenceProvider < Instance service
AssetService < Instance service
m CreateEditableImage CreateEditableMesh
CaptureService < Instance service
m CaptureScreenshot
e CaptureBegan CaptureEnded
`;
