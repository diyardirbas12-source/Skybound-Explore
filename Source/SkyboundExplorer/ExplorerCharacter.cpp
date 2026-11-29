#include "ExplorerCharacter.h"
#include "Camera/CameraComponent.h"
#include "GameFramework/CharacterMovementComponent.h"
#include "GameFramework/Controller.h"
#include "GameFramework/SpringArmComponent.h"
#include "Components/CapsuleComponent.h"

AExplorerCharacter::AExplorerCharacter()
{
    PrimaryActorTick.bCanEverTick = true;
    GetCapsuleComponent()->InitCapsuleSize(42.f, 96.f);
    UCharacterMovementComponent* Movement = GetCharacterMovement();
    Movement->bOrientRotationToMovement = true;
    Movement->RotationRate = FRotator(0.f, 540.f, 0.f);
    Movement->MaxWalkSpeed = 650.f;
    Movement->MaxAcceleration = 2048.f;
    Movement->BrakingDecelerationWalking = 1800.f;
    Movement->JumpZVelocity = 700.f;
    Movement->AirControl = 0.85f;
    bUseControllerRotationPitch = false;
    bUseControllerRotationRoll = false;
    bUseControllerRotationYaw = false;
    CameraBoom = CreateDefaultSubobject<USpringArmComponent>(TEXT("CameraBoom"));
    CameraBoom->SetupAttachment(RootComponent);
    CameraBoom->TargetArmLength = 420.f;
    CameraBoom->SocketOffset = FVector(0.f, 55.f, 70.f);
    CameraBoom->bUsePawnControlRotation = true;
    CameraBoom->bEnableCameraLag = true;
    CameraBoom->CameraLagSpeed = 10.f;
    FollowCamera = CreateDefaultSubobject<UCameraComponent>(TEXT("FollowCamera"));
    FollowCamera->SetupAttachment(CameraBoom, USpringArmComponent::SocketName);
    FollowCamera->bUsePawnControlRotation = false;
}
void AExplorerCharacter::BeginPlay() { Super::BeginPlay(); }
void AExplorerCharacter::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    ApplyMovement();
    if (bIsFlying)
    {
        UCharacterMovementComponent* M = GetCharacterMovement();
        M->Velocity.Z = FMath::FInterpTo(M->Velocity.Z, FlightInput * FlightSpeed, DeltaSeconds, FlightAcceleration);
    }
}
void AExplorerCharacter::ToggleFlight()
{
    UCharacterMovementComponent* M = GetCharacterMovement();
    bIsFlying = !bIsFlying;
    FlightInput = 0.f;
    if (bIsFlying) {
        M->StopMovementImmediately();
        M->SetMovementMode(MOVE_Flying);
        M->MaxFlySpeed = FlightSpeed;
        M->BrakingDecelerationFlying = 1200.f;
        M->GravityScale = 0.f;
    } else {
        M->GravityScale = 1.f;
        M->SetMovementMode(MOVE_Falling);
    }
}
void AExplorerCharacter::SuperJump()
{
    if (!bIsFlying && GetCharacterMovement()->IsMovingOnGround())
        LaunchCharacter(FVector(0.f,0.f,SuperJumpVelocity), true, true);
}
void AExplorerCharacter::SetFlightInput(float Value) { FlightInput = FMath::Clamp(Value,-1.f,1.f); }
void AExplorerCharacter::SetMoveInput(float Forward,float Right)
{
    ForwardInput=FMath::Clamp(Forward,-1.f,1.f);
    RightInput=FMath::Clamp(Right,-1.f,1.f);
}
void AExplorerCharacter::AddCameraInput(float Yaw,float Pitch)
{
    AddControllerYawInput(Yaw); AddControllerPitchInput(Pitch);
}
void AExplorerCharacter::ApplyMovement()
{
    if (!Controller) return;
    const FRotator Yaw(0.f,Controller->GetControlRotation().Yaw,0.f);
    AddMovementInput(FRotationMatrix(Yaw).GetUnitAxis(EAxis::X),ForwardInput);
    AddMovementInput(FRotationMatrix(Yaw).GetUnitAxis(EAxis::Y),RightInput);
}
void AExplorerCharacter::MoveForward(float V) { ForwardInput=FMath::Clamp(V,-1.f,1.f); }
void AExplorerCharacter::MoveRight(float V) { RightInput=FMath::Clamp(V,-1.f,1.f); }
void AExplorerCharacter::TurnAtRate(float V) { AddControllerYawInput(V); }
void AExplorerCharacter::LookUpAtRate(float V) { AddControllerPitchInput(V); }
void AExplorerCharacter::SetupPlayerInputComponent(UInputComponent* P)
{
    Super::SetupPlayerInputComponent(P);
    P->BindAxis(TEXT("MoveForward"),this,&AExplorerCharacter::MoveForward);
    P->BindAxis(TEXT("MoveRight"),this,&AExplorerCharacter::MoveRight);
    P->BindAxis(TEXT("Turn"),this,&AExplorerCharacter::TurnAtRate);
    P->BindAxis(TEXT("LookUp"),this,&AExplorerCharacter::LookUpAtRate);
    P->BindAction(TEXT("Jump"),IE_Pressed,this,&ACharacter::Jump);
    P->BindAction(TEXT("Jump"),IE_Released,this,&ACharacter::StopJumping);
    P->BindAction(TEXT("ToggleFlight"),IE_Pressed,this,&AExplorerCharacter::ToggleFlight);
    P->BindAction(TEXT("SuperJump"),IE_Pressed,this,&AExplorerCharacter::SuperJump);
}
