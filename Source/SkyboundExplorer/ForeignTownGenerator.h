#pragma once
#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "ForeignTownGenerator.generated.h"

UCLASS()
class SKYBOUNDEXPLORER_API AForeignTownGenerator : public AActor
{
    GENERATED_BODY()
public:
    AForeignTownGenerator();
    virtual void OnConstruction(const FTransform& Transform) override;
    UPROPERTY(EditAnywhere, Category="World|Layout", meta=(ClampMin="1",ClampMax="8"))
    int32 BlocksPerSide=2;
    UPROPERTY(EditAnywhere, Category="World|Layout", meta=(ClampMin="8000",ClampMax="30000"))
    float DistrictSize=16000.f;
    UPROPERTY(EditAnywhere, Category="World|Environment") bool bGenerateTrees=true;
    UPROPERTY(EditAnywhere, Category="World|Environment") bool bGenerateStreetFurniture=true;
    UPROPERTY(EditAnywhere, Category="World|Environment") bool bGeneratePark=true;
private:
    UPROPERTY(Transient) TArray<TObjectPtr<UStaticMeshComponent>> GeneratedComponents;
    UStaticMesh* CubeMesh=nullptr;
    UStaticMesh* CylinderMesh=nullptr;
    UStaticMesh* SphereMesh=nullptr;
    UStaticMeshComponent* AddPrimitive(UStaticMesh* Mesh,const FVector& Location,const FVector& Scale,
        const FRotator& Rotation,const FLinearColor& Color,FName Name);
    void BuildRoadNetwork();
    void BuildBlock(const FVector& Center,float HalfExtent,int32 Seed);
    void BuildBuilding(const FVector& Base,float Width,float Depth,int32 Floors,int32 Seed);
    void BuildTree(const FVector& Base,float Scale);
    void BuildCar(const FVector& Base,int32 Seed);
    void BuildPark(const FVector& Center,float Size);
};
