import StationTrace

namespace StationTrace
open Refinement Refinement.WordMemory
open StoreTrace (compare compare_ok checkProgram program_ok bus_ok)
set_option maxRecDepth 8192

-- Check the prefix after the first affected store drains and the final result.
def certificate : Bool :=
  initial.regs.get? .minstret == some 0 &&
  Checkpoint.validInputs mem none Checkpoint.start inputs &&
  checkProgram mem 0 initial (2 * inputs.length) &&
  compare initial (inputs.take 54) && compare initial inputs

theorem checked_agreement (h : certificate = true) :
    InitialRelation Checkpoint.start initial 0 ∧
    EnvironmentAssumptions mem none Checkpoint.start inputs ∧
    dataBus Checkpoint.start (image initial) 0 inputs ∧
    SailPrefix (instruction mem) 0 initial (2 * inputs.length) ∧
    Agreement Checkpoint.start initial 0 (inputs.take 54) ∧
    Agreement Checkpoint.start initial 0 inputs := by
  simp only [certificate,Bool.and_eq_true,beq_iff_eq] at h
  obtain ⟨⟨⟨⟨counter,env⟩,prog⟩,early⟩,last⟩ := h
  exact ⟨⟨⟨default,Checkpoint.reset,rfl,rfl⟩,seed_matches platform Checkpoint.start 0,counter⟩,
    Checkpoint.environment_ok env,bus_ok ..,program_ok prog,compare_ok early,compare_ok last⟩

/-- info: 'StationTrace.checked_agreement' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms checked_agreement

private theorem checked : certificate = true := by native_decide

theorem agreement :
    Agreement Checkpoint.start initial 0 (inputs.take 54) ∧
    Agreement Checkpoint.start initial 0 inputs :=
  (checked_agreement checked).2.2.2.2

#print axioms agreement
end StationTrace
