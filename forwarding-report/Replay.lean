import Refinement
import CheckpointTrace

/-! Regression for forwarding across a dispatch stall and redirect. The proof from the certificate
uses the kernel. Only evaluation of the closed trace uses native_decide. -/
namespace ForwardingTrace
open Refinement Ridecore.Pipeline RideRV32
set_option maxRecDepth 8192
set_option maxHeartbeats 2000000

def code (k : Nat) : Word :=
  if k ≤ 22 then 0x00108093       -- addi x1,x1,1
  else if k ≤ 26 then 0x00001463  -- bne x0,x0,+8
  else if k = 27 then 0x00108113  -- addi x2,x1,1
  else if k = 71 then 0x00000463  -- beq x0,x0,+8
  else 0x00000013                 -- nop

def mem (pc : Word) := code (pc.toNat / 4)

def platform : Machine :=
  match (Reference.loadProgram ((List.range 160).map code)).run default with
  | .ok _ s => s
  | .error .. => default

def initial := seed platform (observe Checkpoint.start 0)

def drive (p : Option Word) (s : State) : Nat → List Input
  | 0 => []
  | n+1 =>
    let i := Checkpoint.supply code p
    i :: drive (Front.pending p s i) (transition_function s i) n

def inputs := drive none Checkpoint.start 67
def retired := retirementCount Checkpoint.start inputs
def arch := observe (inputs.foldl transition_function Checkpoint.start)
  (committedPC Checkpoint.start 0 inputs)

-- Check the held lane, the broadcast and the stored word on successive
-- sides of the relevant edges. The same register reads drive the RTL test.
def probe (cycle : Nat) (s : State) (i : Input) : Bool :=
  let e := s.reserv_alu2.ent0
  match cycle with
  | 16 => s.st_pc_id == 88 && Branch.stall s i && !(Wires.stall_ID s i).getLsbD 0 &&
      !Flight.flag s false
  | 17 => s.st_pc_id == 88 && !Branch.stall s i && !Flight.flag s false
  | 49 => (robInput s i).in_prmiss && s.st_buf_pc_branch == 284 &&
      Flight.busy s (.done .alu2) && s.st_buf_rrftag_alu2 == 22 &&
      !RS.blocked s i .alu2 && Flight.busy s (.alu2 0) && e.st_rrftag == 27 &&
      e.st_valid1 == 0 && e.st_src1 == 22
  | 50 => Flight.busy s (.alu2 0) && e.st_rrftag == 27 &&
      e.st_valid1 == 1 && e.st_src1 == 23
  | _ => true

def replay (s : State) (t : Machine) (g : Ghost) (cycle : Nat) : List Input → Bool
  | [] => Checkpoint.boundary s t g.pending g.pc g.retired
  | i :: rest =>
    let next := transition_function s i
    Checkpoint.boundary s t g.pending g.pc g.retired && probe cycle s i &&
      match (runSteps g.retired (events s i).length).run t with
      | .ok () u => replay next u (g.tick s i (Checkpoint.live next)) (cycle+1) rest
      | .error .. => false

theorem replay_ok {s : State} {t : Machine} {g : Ghost} {cycle : Nat} {xs : List Input}
    (h : replay s t g cycle xs = true) :
    ∃ u, (runSteps g.retired (retirementCount s xs)).run t = .ok () u ∧
      u.regs.get? .minstret = some (BitVec.ofNat 64 (g.retired + retirementCount s xs)) ∧
      Matches u (observe (xs.foldl transition_function s) (committedPC s g.pc xs)) := by
  induction xs generalizing s t g cycle with
  | nil =>
    simp only [replay,Checkpoint.boundary,decide_eq_true_eq] at h
    refine ⟨t,rfl,?_,h.1,h.2.1⟩
    simpa [retirementCount,trace] using h.2.2.1
  | cons i xs ih =>
    simp only [replay,Bool.and_eq_true] at h
    obtain ⟨_,next⟩ := h
    split at next
    · rename_i v step
      obtain ⟨u,rest,counter,matchArch⟩ := ih next
      simp only [retirementCount,trace,List.length_append]
      exact ⟨u,runSteps_append step rest,by
        simpa only [Ghost.tick,retirementCount,Nat.add_assoc] using counter,matchArch⟩
    · contradiction

def certificate : Bool :=
  initial.regs.get? .minstret == some 0 &&
  Checkpoint.validInputs mem none Checkpoint.start inputs &&
  Checkpoint.program mem 0 initial (2 * inputs.length) &&
  retired == 53 && arch.regs 1 == 23 && arch.regs 2 == 24 &&
  replay Checkpoint.start initial Ghost.initial 0 inputs

theorem repaired (checked : certificate = true) :
    InitialRelation Checkpoint.start initial 0 ∧
    EnvironmentAssumptions mem none Checkpoint.start inputs ∧
    SailPrefix (ReferenceInstruction mem) 0 initial (2 * inputs.length) ∧
    retired = 53 ∧ arch.regs 1 = 23 ∧ arch.regs 2 = 24 ∧
    ∃ t, (runSteps 0 retired).run initial = .ok () t ∧
      t.regs.get? .minstret = some (BitVec.ofNat 64 retired) ∧ Matches t arch := by
  simp only [certificate,Bool.and_eq_true,beq_iff_eq] at checked
  obtain ⟨⟨⟨⟨⟨⟨counter,env⟩,supported⟩,n⟩,x⟩,y⟩,run⟩ := checked
  obtain ⟨t,steps,count,agree⟩ := replay_ok run
  exact ⟨⟨⟨default,Checkpoint.reset,rfl,rfl⟩,seed_matches platform Checkpoint.start 0,counter⟩,
    Checkpoint.environment_ok env, Checkpoint.program_ok supported,n,x,y,
    t,steps,by simpa only [Ghost.initial,Nat.zero_add,retired] using count,agree⟩

/-- info: 'ForwardingTrace.repaired' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms repaired

private theorem checked : certificate = true := by native_decide

theorem agreement : ∃ t, (runSteps 0 retired).run initial = .ok () t ∧
    t.regs.get? .minstret = some (BitVec.ofNat 64 retired) ∧ Matches t arch :=
  (repaired checked).2.2.2.2.2.2

#print axioms agreement
end ForwardingTrace
