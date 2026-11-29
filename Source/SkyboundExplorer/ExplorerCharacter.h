#pragma once
#include "CoreMinimal.h"
#include "GameFramework/Character.h"
#include "ExplorerCharacter.generated.h"

class USpringArmComponent;
class UCameraComponent;

UCLASS()
class SKYBOUNDEXPLORER_API AExplorerCharacter : public ACharacter
{
    GENERATED_BODY()
public:
    AExplorerCharacter();
    virtual void SetupPlayerInputComponent(UInputComponent* PlayerInputComponent) override;
    virtual void Tick(float DeltaSeconds) override;

    UFUNCTION(BlueprintCallable, Category="Superpowers") void ToggleFlight();
    UFUNCTION(BlueprintCallable, Category="Superpowers") void SuperJump();
    UFUNCTION(BlueprintCallable, Category="Superpowers") void SetFlightInput(float Value);
    UFUNCTION(BlueprintCallable, Category="Movement") void SetMoveInput(float Forward, float Right);
    UFUNCTION(BlueprintCallable, Category="Camera") void AddCameraInput(float Yaw, float Pitch);

    UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category="Camera") TObjectPtr<USpringArmComponent> CameraBoom;
    UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category="Camera") TObjectPtr<UCameraComponent> FollowCamera;

protected:
    virtual void BeginPlay() override;
    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category="Superpowers", meta=(ClampMin="100.0"))
    float FlightSpeed = 1800.f;
    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category="Superpowers", meta=(ClampMin="100.0"))
    float SuperJumpVelocity = 1800.f;
    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category="Superpowers")
    float FlightAcceleration = 5.f;
    UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category="Superpowers")
    bool bIsFlying = false;
private:
    float FlightInput = 0.f;
    float ForwardInput = 0.f;
    float RightInput = 0.f;
    void MoveForward(float Value);
    void MoveRight(float Value);
    void TurnAtRate(float Value);
    void LookUpAtRate(float Value);
    void ApplyMovement();
};
