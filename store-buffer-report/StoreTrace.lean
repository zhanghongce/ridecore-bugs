import Refinement.WordRefinement
import CheckpointTrace

/-! A trace from reset with a redirect after speculation-label reuse.
All witness computations use the generated pipeline and Sail step. -/
namespace StoreTrace
open Refinement Refinement.WordMemory Ridecore.Pipeline RideRV32 RideRV32.Functions
open Checkpoint (readOnly readOnly_ok)
set_option maxHeartbeats 1500000
set_option maxRecDepth 8192

local instance regDE : ∀ k, DecidableEq (RegisterType k) := by
  intro k
  cases k <;> simp only [RegisterType] <;> infer_instance

local instance : DecidableEq Machine := by
  intro a b
  cases a
  cases b
  letI : DecidableEq Sail.ConcurrencyInterfaceV1.trivialChoiceSource.α := inferInstanceAs (DecidableEq Unit)
  exact decidable_of_iff _ (iff_of_eq
    (Sail.ConcurrencyInterfaceV1.SequentialState.mk.injEq ..).symm)

def translateOK (a : Word) : TR_Result Word ExceptionType → Bool
  | .TR_Address (p,_) => p == a
  | _ => false

def access (s : Machine) (a : Word) (op : AccessType Unit) : Bool :=
  legal a && !check_misaligned a .WORD &&
    readOnly (translateAddr a op) s (translateOK a)

theorem access_ok {s a op} (h : access s a op = true) : accessible s a op := by
  simp only [access,Bool.and_eq_true,Bool.not_eq_true'] at h
  obtain ⟨p,hp,ok⟩ := readOnly_ok h.2
  refine ⟨h.1.1,h.1.2,?_⟩
  cases p <;> simp [translateOK] at ok
  rename_i pair
  obtain ⟨p,⟨⟩⟩ := pair
  simp at ok
  subst p; exact hp

def readOK (s : Machine) (a : Word) : Bool :=
  access s a (.Read ()) &&
    readOnly (mem_read (.Read ()) a 4 false false false) s (fun
      | .MemValue x => x == image s (index a)
      | _ => false)

def writeOK (s : Machine) (a v : Word) : Bool :=
  access s a (.Write ()) &&
    readOnly (mem_write_ea a 4 false false false) s (fun
      | .MemValue _ => true
      | _ => false) &&
    match (mem_write_value a 4 v false false false).run s with
    | .ok (.MemValue true) t => decide (t = writeWord s a v)
    | _ => false

theorem check_read {s a} (h : readOK s a = true) : loadable s a := by
  rw [readOK,Bool.and_eq_true] at h
  obtain ⟨v,hv,ok⟩ := readOnly_ok h.2
  refine ⟨access_ok h.1,?_⟩
  cases v <;> simp at ok
  rwa [← ok]

theorem check_write {s a v} (h : writeOK s a v = true) : writable s a v := by
  simp only [writeOK,Bool.and_eq_true] at h
  obtain ⟨r,hr,ok⟩ := readOnly_ok h.1.2
  refine ⟨access_ok h.1.1,?_,?_⟩
  · cases r <;> simp at ok
    exact hr
  · have save := h.2
    split at save <;> try contradiction
    rename_i t ht
    rw [ht,of_decide_eq_true save]

-- Only the instructions needed by this witness.
def subset (s : Machine) (pc w : Word) : ast → Bool
  | .ITYPE _ => true
  | .BTYPE (imm,_,_,_) => !imm.getLsbD 1
  | .LOAD (imm,r,_,false,.WORD,false,false) =>
      let t := prepared s w pc
      readOnly (rX_bits r) t (fun x => readOK t (x + imm.signExtend 32))
  | .STORE (imm,b,r,.WORD,false,false) =>
      let t := prepared s w pc
      readOnly (rX_bits r) t (fun x => readOnly (rX_bits b) t (writeOK t (x + imm.signExtend 32)))
  | _ => false

theorem subset_ok {s pc w ins} (h : subset s pc w ins = true) : supported s pc w ins := by
  unfold subset at h
  split at h
  · simp [supported,SupportedInstruction]
  · simpa [supported,SupportedInstruction] using h
  · obtain ⟨x,hx,ok⟩ := readOnly_ok h
    exact ⟨x,hx,check_read ok⟩
  · obtain ⟨x,hx,ok⟩ := readOnly_ok h
    obtain ⟨v,hv,pass⟩ := readOnly_ok ok
    exact ⟨x,v,hx,hv,check_write pass⟩
  · contradiction

def checkInsn (mem : Word → Word) (s : Machine) : Bool :=
  match s.regs.get? .PC, (enabled s).regs.get? .cur_privilege with
  | some pc, some p =>
    pc.toNat % 4 == 0 && s.regs.get? .mcountinhibit == some 0 &&
    readOnly (Functions.dispatchInterrupt p) (enabled s) Option.isNone &&
    readOnly (Functions.fetch ()) (enabled s) (Checkpoint.fetchOK (mem pc)) &&
    readOnly (Functions.ext_decode (mem pc)) (fetched s (mem pc)) (subset s pc (mem pc))
  | _, _ => false

theorem instruction_ok {mem : Word → Word} {s : Machine} (h : checkInsn mem s = true) :
    instruction mem s := by
  unfold checkInsn at h
  split at h
  · rename_i pc p hpc hp
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨⟨⟨ha, hc⟩, hi⟩, hf⟩, hd⟩ := h
    obtain ⟨irq, hi, hn⟩ := readOnly_ok hi
    obtain ⟨fr, hf, hw⟩ := readOnly_ok hf
    obtain ⟨ins, hd, hs⟩ := readOnly_ok hd
    refine ⟨pc, p, ins, hpc, ha, ⟨hc, hp, ?_, ?_, hd⟩, subset_ok hs⟩
    · simpa [Option.isNone_iff_eq_none.mp hn] using hi
    · cases fr <;> simp [Checkpoint.fetchOK] at hw
      simpa [hw] using hf
  · contradiction

def checkProgram (mem : Word → Word) (k : Nat) (s : Machine) : Nat → Bool
  | 0 => true
  | n+1 => checkInsn mem s && match (Functions.step k).run s with
    | .ok true t => checkProgram mem (k+1) t n
    | _ => false

theorem program_ok {mem : Word → Word} {k : Nat} {s : Machine} {n : Nat}
    (h : checkProgram mem k s n = true) : SailPrefix (instruction mem) k s n := by
  induction n generalizing k s with
  | zero => trivial
  | succ n ih =>
    rw [checkProgram, Bool.and_eq_true] at h
    rw [SailPrefix]
    refine ⟨instruction_ok h.1, fun t ht => ?_⟩
    have rest := h.2
    rw [ht] at rest
    exact ih rest

def code (k : Nat) : Word :=
  if k < 18 then 0x00108093        -- addi x1,x1,1
  else if k == 19 then 0x40002023  -- sw x0,1024(x0)
  else if k < 24 then 0x00001463   -- bne x0,x0,+8
  else if k == 24 then 0x00000463  -- beq x0,x0,+8
  else if k == 26 then 0x40002103  -- lw x2,1024(x0)
  else if k == 256 then 85         -- initial data
  else 0x00000013

def mem (pc : Word) := code (pc.toNat / 4)

def platform : Machine :=
  match (Reference.loadProgram ((List.range 257).map code)).run default with
  | .ok _ s => s
  | .error .. => default

def initial := seed platform (observe Checkpoint.start 0)

def drive (code : Nat → Word) (p : Option Word) (s : State) (m : RAM) (d : Word) : Nat → List Input
  | 0 => []
  | n+1 =>
    let i := { Checkpoint.supply code p with in_dmem_data := d }
    i :: drive code (Front.pending p s i) (transition_function s i)
      (clock s m) (m (index (out_dmem_addr s))) n

theorem bus_ok (code p s m d n) : dataBus s m d (drive code p s m d n) := by
  induction n generalizing p s m d with
  | zero => trivial
  | succ n ih =>
    rw [drive,dataBus]
    exact ⟨rfl,ih ..⟩

def inputs := drive code none Checkpoint.start (image initial) 0 49
def retired := retirementCount Checkpoint.start inputs
def final := inputs.foldl transition_function Checkpoint.start
def arch := observe final (committedPC Checkpoint.start 0 inputs)
def ram := committed final (physical Checkpoint.start (image initial) inputs)

def sailResult : Bool :=
  match (runSteps 0 retired).run initial with
  | .ok () t => readOnly (rX_bits 2) t (· == 0) && image t 256 == 0
  | .error .. => false

-- Keep the memory function inside a pair. This shares one pipeline
-- execution across all 2048 word lookups in the executable certificate.
def snapshot (s : State) (m : RAM) : List Input → State × RAM
  | [] => (s,m)
  | i :: rest =>
    let next := if out_dmem_we s then update m (out_dmem_addr s) (out_dmem_wdata s) else m
    snapshot (transition_function s i) next rest

theorem snapshot_ok (s m xs) :
    snapshot s m xs = (xs.foldl transition_function s,physical s m xs) := by
  induction xs generalizing s m with
  | nil => rfl
  | cons i xs ih =>
    rw [snapshot,ih]
    rfl

def compare (initial : Machine) (xs : List Input) : Bool :=
  let (s,words) := snapshot Checkpoint.start (image initial) xs
  let n := retirementCount Checkpoint.start xs
  let a := observe s (committedPC Checkpoint.start 0 xs)
  let m := committed s words
  match (runSteps 0 n).run initial with
  | .ok () t =>
    decide (t.regs.get? .PC = some a.pc ∧
       (a.regs 0 = 0 ∧ ∀ r, r ≠ 0 → t.regs.get? (key r) = some (value r (a.regs r))) ∧
       t.regs.get? .minstret = some (0 + BitVec.ofNat 64 n) ∧
       ∀ k : Index, image t k = m k)
  | _ => false

theorem compare_ok {initial xs} (h : compare initial xs = true) : Agreement Checkpoint.start initial 0 xs := by
  unfold compare at h
  rw [snapshot_ok] at h
  dsimp only at h
  split at h
  · rename_i t run
    obtain ⟨pc,regs,inc,mem⟩ := of_decide_eq_true h
    exact ⟨retirement_bound ..,t,run,inc,⟨pc,regs⟩,funext mem⟩
  · contradiction

end StoreTrace
