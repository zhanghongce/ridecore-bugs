import StoreTrace
namespace HeldTrace
open Refinement Refinement.WordMemory Ridecore.Pipeline RideRV32 RideRV32.Functions
open StoreTrace (drive bus_ok checkProgram program_ok)
open Checkpoint (readOnly readOnly_ok)
set_option maxHeartbeats 1500000
set_option maxRecDepth 8192

def code (k : Nat) : Word :=
  if k < 23 then 0x00108093
  else if k < 25 then 0x00008463
  else if k < 58 then
    let j := k - 25
    BitVec.ofNat 32 (0x40002023 + (j % 8) * 512 + (j / 8) * 33554432)
  else if k < 62 then 0x00001463
  else if k == 62 then 0x00000463
  else if k == 64 then 0x48002103
  else if 256 ≤ k ∧ k < 289 then 85
  else 0x00000013
def mem (pc : Word) := code (pc.toNat / 4)
def platform : Machine :=
  match (Reference.loadProgram ((List.range 289).map code)).run default with
  | .ok _ s => s
  | .error .. => default
def initial := seed platform (observe Checkpoint.start 0)
def inputs := drive code none Checkpoint.start (image initial) 0 100
def retired := retirementCount Checkpoint.start inputs
def final := inputs.foldl transition_function Checkpoint.start
def arch := observe final (committedPC Checkpoint.start 0 inputs)
def ram := committed final (physical Checkpoint.start (image initial) inputs)

def sailResult : Bool :=
  match (runSteps 0 retired).run initial with
  | .ok () t => readOnly (rX_bits 2) t (· == 0) && image t 288 == 0
  | .error .. => false

end HeldTrace
