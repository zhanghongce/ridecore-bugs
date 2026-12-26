import CheckpointTrace

/-! Compare the eight-instruction Sail trace with the generated pipeline
at the predictor boundary. The separate Verilog test drives the actual BTB.
Here we supply the corresponding taken predictions explicitly. -/
namespace BTBReplay
open Refinement Ridecore.Pipeline

def word : Nat → Word
  | 0 => 0x00108093   -- addi x1,x1,1
  | 2 => 0x7f90006f   -- jal x0,+4088
  | 1024 => 0x800ff06f -- jal x0,-4096
  | _ => 0x00000013

def program := (List.range 1025).map word

-- Fetch independently at Sail's own PC. Record the PC before each step
-- so a repeated ADDI is visible even before checking the final register.
open RideRV32 RideRV32.Functions in
def sailTrace : SailM (Array Nat × Nat × Nat) := do
  Reference.loadProgram program
  let mut pcs := #[]
  for k in [:8] do
    pcs := pcs.push (← readReg .PC).toNat
    let before ← readReg .minstret
    let ok ← step k
    RideRV32.assert (ok && (← readReg .minstret) == before + 1) "Sail step failed"
  return (pcs, (← readReg .PC).toNat, (← rX 1).toNat)

#guard match sailTrace.run default with
  | .ok result _ => result == (#[0,4,8,4096,0,4,8,4096],0,2)
  | .error _ _ => false

def wellFormed (s : State) (i : Input) : Bool := by
  letI : Decidable (PredictorWellFormed s i) := by unfold PredictorWellFormed; infer_instance
  exact decide (PredictorWellFormed s i)

/-- After reset, both jumps initially miss. The first update of slot 0
occurs on cycle 12. From then on the two jumps have trained entries.
Return retired PCs, final x1, and cycles violating the predictor contract. -/
def replay (staleHit : Bool) : Array Nat × Nat × Array Nat := Id.run do
  let mut s := Checkpoint.start
  let mut pending := none
  let mut pcs := #[]
  let mut bad := #[]
  for cycle in [:40] do
    let taken := (cycle == 12 && staleHit) || (cycle > 12 && (s.st_pc == 8 || s.st_pc == 4096))
    let i := { Checkpoint.supply word pending with
      in_pred_hit := taken, in_pred_taken := taken
      in_pred_target := if s.st_pc == 8 then 4096 else 0 }
    if !wellFormed s i then bad := bad.push cycle
    for e in events s i do pcs := pcs.push e.pc.toNat
    pending := Front.pending pending s i
    s := transition_function s i
    if pcs.size ≥ 8 then break
  return (pcs, ((observe s 0).regs 1).toNat, bad)

#guard replay true == (#[0,4,8,4096,0,4,0,4],3,#[12])
#guard replay false == (#[0,4,8,4096,0,4,8,4096],2,#[])
end BTBReplay
