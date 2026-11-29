#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"
#include "ExplorerGameMode.generated.h"

UCLASS()
class SKYBOUNDEXPLORER_API AExplorerGameMode : public AGameModeBase
{
    GENERATED_BODY()
public:
    AExplorerGameMode();
protected:
    virtual void BeginPlay() override;
private:
    UPROPERTY(EditDefaultsOnly, Category="World")
    bool bSpawnProceduralTown = true;
};
