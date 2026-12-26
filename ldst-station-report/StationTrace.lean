import StoreTrace

/-! A wrapped memory station with three stores and a reused branch label. -/
namespace StationTrace
open Refinement Refinement.WordMemory Ridecore.Pipeline
set_option maxRecDepth 8192

def code (k : Nat) : Word :=
  if k == 0 then 0x40002623       -- sw x0,1036(x0)
  else if k == 1 then 0x40002823  -- sw x0,1040(x0)
  else if k < 24 then 0x00108093  -- addi x1,x1,1
  else if k == 24 then 0x40102023 -- sw x1,1024(x0)
  else if k == 26 then 0x40002223 -- sw x0,1028(x0)
  else if k == 28 then 0x40002423 -- sw x0,1032(x0)
  else if k < 32 then 0x00001463  -- bne x0,x0,+8
  else if k == 32 then 0x00000463 -- beq x0,x0,+8
  else if 256 ≤ k ∧ k ≤ 258 then 85
  else 0x00000013

def mem (pc : Word) := code (pc.toNat / 4)
def platform : Machine :=
  match (Reference.loadProgram ((List.range 261).map code)).run default with
  | .ok _ s => s
  | .error .. => default
def initial := seed platform (observe Checkpoint.start 0)
def inputs := StoreTrace.drive code none Checkpoint.start (image initial) 0 60
def retired := retirementCount Checkpoint.start inputs
def final := inputs.foldl transition_function Checkpoint.start
def ram := committed final (physical Checkpoint.start (image initial) inputs)

def sailResult : Bool :=
  match (runSteps 0 retired).run initial with
  | .ok () t => image t 256 == 22 && image t 258 == 85
  | .error .. => false

end StationTrace
