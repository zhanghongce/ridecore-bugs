import HeldTrace
open StoreTrace (bus_ok program_ok checkProgram)

namespace HeldTrace
open Refinement Refinement.WordMemory RideRV32.Functions
open Checkpoint (readOnly readOnly_ok)
set_option maxHeartbeats 1500000
set_option maxRecDepth 8192

def certificate : Bool :=
  initial.regs.get? .minstret == some 0 &&
  Checkpoint.validInputs mem none Checkpoint.start inputs &&
  checkProgram mem 0 initial (2 * inputs.length) &&
  retired == 77 && arch.regs 2 == 85 && ram 288 == 85 && sailResult

theorem witness (checked : certificate = true) :
    InitialRelation Checkpoint.start initial 0 ∧
    EnvironmentAssumptions mem none Checkpoint.start inputs ∧
    dataBus Checkpoint.start (image initial) 0 inputs ∧
    SailPrefix (instruction mem) 0 initial (2 * inputs.length) ∧
    retired = 77 ∧ arch.regs 2 = 85 ∧ ram 288 = 85 ∧
    ∃ t, (runSteps 0 retired).run initial = .ok () t ∧
      (rX_bits 2).run t = .ok 0 t ∧ image t 288 = 0 := by
  simp only [certificate,Bool.and_eq_true,beq_iff_eq] at checked
  obtain ⟨⟨⟨⟨⟨⟨counter,env⟩,prog⟩,n⟩,rtl⟩,data⟩,sail⟩ := checked
  refine ⟨⟨⟨default,Checkpoint.reset,rfl,rfl⟩,seed_matches platform Checkpoint.start 0,counter⟩,
    Checkpoint.environment_ok env,bus_ok ..,program_ok prog,n,rtl,data,?_⟩
  unfold sailResult at sail
  split at sail
  · rename_i t run
    rw [Bool.and_eq_true,beq_iff_eq] at sail
    obtain ⟨x,hx,z⟩ := readOnly_ok sail.1
    exact ⟨t,run,by rwa [beq_iff_eq.mp z] at hx,sail.2⟩
  · cases sail

-- Even the GPR-only conclusion fails, independently of the definition
-- chosen for the memory observation at the final clock boundary.
theorem refute (checked : certificate = true) : ¬ Agreement Checkpoint.start initial 0 inputs := by
  obtain ⟨_,_,_,_,_,rtl,_,t,step,x2,_⟩ := witness checked
  intro correct
  obtain ⟨_,u,run,_,regs,_⟩ := correct
  change (runSteps 0 retired).run initial = .ok () u at run
  rw [step] at run
  cases run
  change Matches t arch at regs
  have h := (read_gpr regs.regs 2).symm.trans x2
  rw [rtl] at h
  exact (by decide : (85 : Word) ≠ 0) (EStateM.Result.ok.inj h).1

/-- info: 'HeldTrace.refute' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms refute

private theorem checked : certificate = true := by native_decide

theorem counterexample : ¬ Agreement Checkpoint.start initial 0 inputs := refute checked

theorem not_obligation : ¬ Obligation := by
  intro h
  obtain ⟨init,env,bus,prog,_⟩ := witness checked
  exact counterexample (agreement_of_lanes h init env bus (prog.take (retirement_bound _ _)))

#print axioms counterexample
end HeldTrace
