#include "ExplorerGameMode.h"
#include "ExplorerCharacter.h"
#include "ForeignTownGenerator.h"
#include "Engine/World.h"

AExplorerGameMode::AExplorerGameMode()
{
    DefaultPawnClass = AExplorerCharacter::StaticClass();
}

void AExplorerGameMode::BeginPlay()
{
    Super::BeginPlay();
    if (bSpawnProceduralTown && GetWorld())
    {
        FActorSpawnParameters Params;
        Params.Name = TEXT("ProceduralForeignTown");
        Params.SpawnCollisionHandlingOverride = ESpawnActorCollisionHandlingMethod::AlwaysSpawn;
        GetWorld()->SpawnActor<AForeignTownGenerator>(AForeignTownGenerator::StaticClass(), FVector::ZeroVector, FRotator::ZeroRotator, Params);
    }
}
