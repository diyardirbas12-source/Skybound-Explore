#include "ForeignTownGenerator.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/StaticMesh.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "UObject/ConstructorHelpers.h"

AForeignTownGenerator::AForeignTownGenerator()
{
    PrimaryActorTick.bCanEverTick = false;
    RootComponent = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
    static ConstructorHelpers::FObjectFinder<UStaticMesh> Cube(TEXT("/Engine/BasicShapes/Cube.Cube"));
    static ConstructorHelpers::FObjectFinder<UStaticMesh> Cylinder(TEXT("/Engine/BasicShapes/Cylinder.Cylinder"));
    static ConstructorHelpers::FObjectFinder<UStaticMesh> Sphere(TEXT("/Engine/BasicShapes/Sphere.Sphere"));
    if (Cube.Succeeded()) CubeMesh = Cube.Object;
    if (Cylinder.Succeeded()) CylinderMesh = Cylinder.Object;
    if (Sphere.Succeeded()) SphereMesh = Sphere.Object;
}
void AForeignTownGenerator::OnConstruction(const FTransform& Transform)
{
    Super::OnConstruction(Transform);
    for (UStaticMeshComponent* C : GeneratedComponents) if (IsValid(C)) C->DestroyComponent();
    GeneratedComponents.Reset();
    BuildRoadNetwork();
    const float Span=DistrictSize/FMath::Max(1,BlocksPerSide), Gap=1500.f;
    for(int32 X=0;X<BlocksPerSide;++X) for(int32 Y=0;Y<BlocksPerSide;++Y) {
        FVector C(-DistrictSize*.5f+Span*(X+.5f),-DistrictSize*.5f+Span*(Y+.5f),0);
        BuildBlock(C,(Span-Gap)*.5f,X*97+Y*31+17);
    }
    if(bGeneratePark) BuildPark(FVector(DistrictSize*.27f,-DistrictSize*.25f,4.f),2400.f);
}
UStaticMeshComponent* AForeignTownGenerator::AddPrimitive(UStaticMesh* Mesh,const FVector& Loc,const FVector& Scale,const FRotator& Rot,const FLinearColor& Color,FName Name)
{
    if(!Mesh||!RootComponent)return nullptr;
    auto* C=NewObject<UStaticMeshComponent>(this,Name);
    C->SetStaticMesh(Mesh); C->SetMobility(EComponentMobility::Static); C->SetCollisionProfileName(TEXT("BlockAll"));
    C->SetupAttachment(RootComponent); C->SetRelativeLocation(Loc); C->SetRelativeRotation(Rot); C->SetRelativeScale3D(Scale); C->RegisterComponent();
    auto* M=UMaterialInstanceDynamic::Create(UMaterial::GetDefaultMaterial(MD_Surface),this);
    if(M){M->SetVectorParameterValue(TEXT("BaseColor"),Color);C->SetMaterial(0,M);}
    GeneratedComponents.Add(C); return C;
}
void AForeignTownGenerator::BuildRoadNetwork()
{
    const float L=DistrictSize+2200.f,W=1050.f;
    const FLinearColor Asphalt(.055f,.065f,.075f,1),Concrete(.42f,.43f,.42f,1),White(.88f,.88f,.82f,1),Yellow(.95f,.72f,.12f,1);
    AddPrimitive(CubeMesh,FVector(0,0,-20),FVector(L/100,W/100,.18f),FRotator::ZeroRotator,Asphalt,TEXT("MainStreetEW"));
    AddPrimitive(CubeMesh,FVector(0,0,-18),FVector(W/100,L/100,.18f),FRotator::ZeroRotator,Asphalt,TEXT("MainStreetNS"));
    for(int32 S:{-1,1}){
        AddPrimitive(CubeMesh,FVector(0,S*650.f,4),FVector(L/100,2,.12f),FRotator::ZeroRotator,Concrete,TEXT("SidewalkEW"));
        AddPrimitive(CubeMesh,FVector(S*650.f,0,4),FVector(2,L/100,.12f),FRotator::ZeroRotator,Concrete,TEXT("SidewalkNS"));
    }
    for(int32 I=-8;I<=8;++I){float P=I*850.f;
        AddPrimitive(CubeMesh,FVector(P,0,-7),FVector(3.2f,.12f,.025f),FRotator::ZeroRotator,White,TEXT("LaneDash"));
        AddPrimitive(CubeMesh,FVector(0,P,-7),FVector(.12f,3.2f,.025f),FRotator::ZeroRotator,White,TEXT("LaneDash"));
    }
    AddPrimitive(CubeMesh,FVector(0,-18,-5),FVector(L/100,.035f,.02f),FRotator::ZeroRotator,Yellow,TEXT("CenterLine"));
    AddPrimitive(CubeMesh,FVector(-18,0,-5),FVector(.035f,L/100,.02f),FRotator::ZeroRotator,Yellow,TEXT("CenterLine"));
}
void AForeignTownGenerator::BuildBlock(const FVector& Center,float Half,int32 Seed)
{
    FRandomStream R(Seed); const float Margin=260.f,Cell=(Half*2-Margin*3)/2;
    for(int32 X=0;X<2;++X)for(int32 Y=0;Y<2;++Y){
        float W=R.FRandRange(720.f,Cell-120.f),D=R.FRandRange(650.f,Cell-100.f);
        FVector P(Center.X-Half+Margin+X*(Cell+Margin)+Cell*.5f,Center.Y-Half+Margin+Y*(Cell+Margin)+Cell*.5f,0);
        BuildBuilding(P,W,D,R.RandRange(2,5),Seed+X*13+Y*29);
        if(bGenerateTrees){BuildTree(P+FVector(-W*.65f,-D*.65f,0),R.FRandRange(.75f,1.25f));BuildTree(P+FVector(W*.65f,D*.65f,0),R.FRandRange(.75f,1.2f));}
    }
    BuildCar(Center+FVector(-Half*.35f,-Half*.82f,0),Seed);
    BuildCar(Center+FVector(Half*.35f,Half*.82f,0),Seed+8);
    if(bGenerateStreetFurniture){
        AddPrimitive(CylinderMesh,Center+FVector(-Half+100,0,260),FVector(.09f,.09f,2.6f),FRotator::ZeroRotator,FLinearColor(.12f,.14f,.16f,1),TEXT("StreetLampPost"));
        AddPrimitive(CubeMesh,Center+FVector(-Half+100,0,530),FVector(.65f,.12f,.08f),FRotator::ZeroRotator,FLinearColor(1,.82f,.55f,1),TEXT("StreetLampHead"));
    }
}
void AForeignTownGenerator::BuildBuilding(const FVector& B,float W,float D,int32 Floors,int32 Seed)
{
    FRandomStream R(Seed); const float FH=330.f,H=Floors*FH;
    const FLinearColor Facades[]={FLinearColor(.72f,.68f,.59f,1),FLinearColor(.78f,.77f,.72f,1),FLinearColor(.48f,.55f,.58f,1),FLinearColor(.68f,.55f,.43f,1),FLinearColor(.82f,.80f,.73f,1)};
    const FLinearColor Wall=Facades[R.RandRange(0,4)],Roof(.16f,.18f,.20f,1),Glass(.035f,.12f,.18f,1),Trim(.88f,.84f,.74f,1);
    AddPrimitive(CubeMesh,B+FVector(0,0,H*.5f),FVector(W/100,D/100,H/100),FRotator::ZeroRotator,Wall,TEXT("BuildingFacade"));
    AddPrimitive(CubeMesh,B+FVector(0,0,H+22),FVector((W+55)/100,(D+55)/100,.38f),FRotator::ZeroRotator,Roof,TEXT("FlatRoofCap"));
    AddPrimitive(CubeMesh,B+FVector(0,0,H+75),FVector(W/100,.12f,.85f),FRotator::ZeroRotator,Trim,TEXT("RoofParapet"));
    int32 Columns=FMath::Max(2,FMath::FloorToInt(W/190.f));
    for(int32 F=0;F<Floors;++F){float Z=90+F*FH;for(int32 C=0;C<Columns;++C){
        float X=-W*.5f+(C+1.f)*W/(Columns+1.f);
        AddPrimitive(CubeMesh,B+FVector(X,-D*.501f,Z),FVector(.92f,.045f,1.35f),FRotator::ZeroRotator,Glass,TEXT("WindowGlass"));
        AddPrimitive(CubeMesh,B+FVector(X,-D*.505f,Z),FVector(1.02f,.06f,.07f),FRotator::ZeroRotator,Trim,TEXT("WindowSill"));
        AddPrimitive(CubeMesh,B+FVector(X,-D*.506f,Z),FVector(.055f,.065f,1.42f),FRotator::ZeroRotator,Trim,TEXT("WindowFrame"));
    }}
    AddPrimitive(CubeMesh,B+FVector(0,-D*.507f,105),FVector(1.05f,.07f,2.1f),FRotator::ZeroRotator,FLinearColor(.12f,.085f,.06f,1),TEXT("EntranceDoor"));
    AddPrimitive(CubeMesh,B+FVector(0,-D*.56f,225),FVector(2.1f,.75f,.13f),FRotator::ZeroRotator,Roof,TEXT("EntranceCanopy"));
    for(int32 F=0;F<Floors;++F)for(int32 C=0;C<2;++C){float Y=-D*.25f+C*D*.5f;
        AddPrimitive(CubeMesh,B+FVector(W*.501f,Y,90+F*FH),FVector(.045f,.95f,1.3f),FRotator::ZeroRotator,Glass,TEXT("SideWindow"));
    }
}
void AForeignTownGenerator::BuildTree(const FVector& B,float S)
{
    AddPrimitive(CylinderMesh,B+FVector(0,0,145*S),FVector(.24f*S,.24f*S,1.45f*S),FRotator::ZeroRotator,FLinearColor(.22f,.12f,.055f,1),TEXT("TreeTrunk"));
    const FLinearColor G[]={FLinearColor(.075f,.25f,.10f,1),FLinearColor(.12f,.32f,.13f,1),FLinearColor(.18f,.36f,.15f,1)};
    AddPrimitive(SphereMesh,B+FVector(0,0,390*S),FVector(2.1f*S,1.8f*S,2.6f*S),FRotator::ZeroRotator,G[FMath::RandRange(0,2)],TEXT("TreeCanopy"));
}
void AForeignTownGenerator::BuildCar(const FVector& B,int32 Seed)
{
    FRandomStream R(Seed); const FLinearColor P[]={FLinearColor(.08f,.12f,.18f,1),FLinearColor(.62f,.08f,.055f,1),FLinearColor(.72f,.72f,.68f,1),FLinearColor(.12f,.24f,.16f,1)};
    AddPrimitive(CubeMesh,B+FVector(0,0,85),FVector(4.5f,1.85f,.72f),FRotator::ZeroRotator,P[R.RandRange(0,3)],TEXT("CarBody"));
    AddPrimitive(CubeMesh,B+FVector(-15,0,145),FVector(2.25f,1.55f,.72f),FRotator::ZeroRotator,FLinearColor(.035f,.10f,.15f,1),TEXT("CarCabin"));
    for(float X:{-1.35f,1.35f})for(float Y:{-1.f,1.f})
        AddPrimitive(CylinderMesh,B+FVector(X*100,Y*100,45),FVector(.42f,.42f,.18f),FRotator(90,0,0),FLinearColor(.025f,.025f,.03f,1),TEXT("CarWheel"));
    AddPrimitive(CubeMesh,B+FVector(225,0,82),FVector(.08f,1.2f,.16f),FRotator::ZeroRotator,FLinearColor(1,.9f,.65f,1),TEXT("Headlights"));
}
void AForeignTownGenerator::BuildPark(const FVector& C,float S)
{
    AddPrimitive(CubeMesh,C,FVector(S/50,S/50,.12f),FRotator::ZeroRotator,FLinearColor(.16f,.29f,.13f,1),TEXT("ParkGrass"));
    const FLinearColor Path(.62f,.58f,.48f,1);
    AddPrimitive(CubeMesh,C+FVector(0,0,9),FVector(S/100,.85f,.08f),FRotator::ZeroRotator,Path,TEXT("ParkWalkway"));
    AddPrimitive(CubeMesh,C+FVector(0,0,10),FVector(.85f,S/100,.08f),FRotator::ZeroRotator,Path,TEXT("ParkWalkway"));
    for(int32 I=0;I<12;++I){float A=I*6.2831853f/12.f;BuildTree(C+FVector(FMath::Cos(A)*S*.38f,FMath::Sin(A)*S*.38f,0),.8f+.2f*FMath::Abs(FMath::Sin(A*3.f)));}
}
