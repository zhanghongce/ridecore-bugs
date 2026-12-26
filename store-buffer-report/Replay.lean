import StoreTrace

/-! Regression on the repaired pipeline.
Use the same reset, data bus and instruction stream as the counterexample. -/
namespace StoreTrace
open Refinement Refinement.WordMemory
set_option maxHeartbeats 1800000
set_option maxRecDepth 8192

-- Include the prefix at which SW has retired but has not yet drained.
def certificate : Bool :=
  initial.regs.get? .minstret == some 0 &&
  Checkpoint.validInputs mem none Checkpoint.start inputs &&
  checkProgram mem 0 initial (2 * inputs.length) && retired == 27 &&
  arch.regs 2 == 0 && ram 256 == 0 &&
  compare initial (inputs.take 43) && compare initial inputs

theorem checked_agreement (h : certificate = true) :
    InitialRelation Checkpoint.start initial 0 ∧
    EnvironmentAssumptions mem none Checkpoint.start inputs ∧
    dataBus Checkpoint.start (image initial) 0 inputs ∧
    SailPrefix (instruction mem) 0 initial (2 * inputs.length) ∧
    Agreement Checkpoint.start initial 0 (inputs.take 43) ∧
    Agreement Checkpoint.start initial 0 inputs := by
  simp only [certificate,Bool.and_eq_true,beq_iff_eq] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨counter,env⟩,prog⟩,_⟩,_⟩,_⟩,early⟩,last⟩ := h
  exact ⟨⟨⟨default,Checkpoint.reset,rfl,rfl⟩,seed_matches platform Checkpoint.start 0,counter⟩,
    Checkpoint.environment_ok env,bus_ok ..,program_ok prog,compare_ok early,compare_ok last⟩

/-- info: 'StoreTrace.checked_agreement' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms checked_agreement

private theorem checked : certificate = true := by native_decide

theorem agreement : Agreement Checkpoint.start initial 0 inputs :=
  (checked_agreement checked).2.2.2.2.2

#print axioms agreement

-- A passing control with a nonzero value, a negative offset, forwarding
-- to a dependent instruction and a second store to the same address.
namespace Control

def words : Nat → Word
  | 0 => 0x40400093  -- addi x1,x0,1028
  | 1 => 0xff900113  -- addi x2,x0,-7
  | 2 => 0xfe20ae23  -- sw x2,-4(x1)
  | 3 => 0xffc0a183  -- lw x3,-4(x1)
  | 4 => 0x00818213  -- addi x4,x3,8
  | 5 => 0x40402023  -- sw x4,1024(x0)
  | 6 => 0x40002283  -- lw x5,1024(x0)
  | 256 => 85
  | _ => 0x00000013

def codeAt (pc : Word) := words (pc.toNat / 4)
def loaded : Machine :=
  match (Reference.loadProgram ((List.range 257).map words)).run default with
  | .ok _ s => s
  | .error .. => default
def start := seed loaded (observe Checkpoint.start 0)
def trace := drive words none Checkpoint.start (image start) 0 26

def check : Bool :=
  start.regs.get? .minstret == some 0 &&
  Checkpoint.validInputs codeAt none Checkpoint.start trace &&
  checkProgram codeAt 0 start (2 * trace.length) &&
  (observe (trace.foldl Ridecore.Pipeline.transition_function Checkpoint.start) 0).regs 5 == 1 &&
  compare start trace

theorem passes (h : check = true) :
    InitialRelation Checkpoint.start start 0 ∧
    EnvironmentAssumptions codeAt none Checkpoint.start trace ∧
    dataBus Checkpoint.start (image start) 0 trace ∧
    SailPrefix (instruction codeAt) 0 start (2 * trace.length) ∧
    Agreement Checkpoint.start start 0 trace := by
  simp only [check,Bool.and_eq_true,beq_iff_eq] at h
  obtain ⟨⟨⟨⟨cnt,env⟩,prog⟩,_⟩,ok⟩ := h
  exact ⟨⟨⟨default,Checkpoint.reset,rfl,rfl⟩,seed_matches loaded Checkpoint.start 0,cnt⟩,
    Checkpoint.environment_ok env,bus_ok ..,program_ok prog,compare_ok ok⟩

theorem agreement : Agreement Checkpoint.start start 0 trace :=
  (passes (by native_decide)).2.2.2.2

end Control
end StoreTrace
