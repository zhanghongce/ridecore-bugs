import StationTrace
open StoreTrace (bus_ok program_ok checkProgram)

namespace StationTrace
open Refinement Refinement.WordMemory
set_option maxHeartbeats 1500000
set_option maxRecDepth 8192

def certificate : Bool :=
  initial.regs.get? .minstret == some 0 &&
  Checkpoint.validInputs mem none Checkpoint.start inputs &&
  checkProgram mem 0 initial (2 * inputs.length) &&
  retired == 26 && ram 256 == 85 && ram 258 == 0 && sailResult

theorem witness (checked : certificate = true) :
    InitialRelation Checkpoint.start initial 0 ∧
    EnvironmentAssumptions mem none Checkpoint.start inputs ∧
    dataBus Checkpoint.start (image initial) 0 inputs ∧
    SailPrefix (instruction mem) 0 initial (2 * inputs.length) ∧
    retired = 26 ∧ ram 256 = 85 ∧ ram 258 = 0 ∧
    ∃ t, (runSteps 0 retired).run initial = .ok () t ∧
      image t 256 = 22 ∧ image t 258 = 85 := by
  simp only [certificate,Bool.and_eq_true,beq_iff_eq] at checked
  obtain ⟨⟨⟨⟨⟨⟨counter,env⟩,prog⟩,n⟩,rtl⟩,data⟩,sail⟩ := checked
  refine ⟨⟨⟨default,Checkpoint.reset,rfl,rfl⟩,seed_matches platform Checkpoint.start 0,counter⟩,
    Checkpoint.environment_ok env,bus_ok ..,program_ok prog,n,rtl,data,?_⟩
  unfold sailResult at sail
  split at sail
  · rename_i t run
    simp only [Bool.and_eq_true,beq_iff_eq] at sail
    exact ⟨t,run,sail⟩
  · cases sail

theorem refute (checked : certificate = true) : ¬ Agreement Checkpoint.start initial 0 inputs := by
  obtain ⟨_,_,_,_,_,rtl,_,t,step,sail,_⟩ := witness checked
  intro correct
  obtain ⟨_,u,run,_,_,memEq⟩ := correct
  change (runSteps 0 retired).run initial = .ok () u at run
  rw [step] at run
  cases run
  change image t = ram at memEq
  rw [memEq,rtl] at sail
  exact (by decide : (85 : Word) ≠ 22) sail

/-- info: 'StationTrace.refute' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms refute

private theorem checked : certificate = true := by native_decide

theorem counterexample : ¬ Agreement Checkpoint.start initial 0 inputs := refute checked

theorem not_obligation : ¬ Obligation := by
  intro h
  obtain ⟨init,env,bus,prog,_⟩ := witness checked
  exact counterexample (agreement_of_lanes h init env bus (prog.take (retirement_bound _ _)))

#print axioms counterexample
end StationTrace
