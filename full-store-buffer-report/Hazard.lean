import Refinement.StoreBuffer

/-! On a full buffer the load/store unit suppresses completion but still
writes the oldest slot. This implication is independent of the program. -/
namespace FullTrace
open Ridecore Pipeline Refinement Refinement.WordMemory
set_option maxRecDepth 8192
set_option maxHeartbeats 1600000

theorem overwrite_while_waiting (s : State) (i : Input) (hr : i.in_reset = false)
    (hm : (seiryuInput s i).in_prmiss = false)
    (busy : s.seiryu.st_busy.getLsbD 0 = true)
    (store : (seiryuInput s i).in_dstval = false)
    (full : (seiryuInput s i).in_fullsb = true) :
    let t := transition_function s i
    (sbInput s i).in_stfin = true ∧ t.seiryu.st_insnvalid_latch.getLsbD 0 = false ∧
    (t.sb.mem_addr s.sb.st_retptr.toFin,t.sb.mem_data s.sb.st_retptr.toFin) =
      ((sbInput s i).in_staddr,(sbInput s i).in_stdata) := by
  have fin : (sbInput s i).in_stfin = true := by
    let l := seiryuInput s i
    change (BitVec.ofBool (Exunit_ldst.out_stfin s.seiryu l.in_dstval l.in_prmiss
      l.in_specbit l.in_spectag l.in_spectagfix)).getLsbD 0 = true
    simp only [l,Exunit_ldst.out_stfin,hm,store,BitVec.zeroExtend,BitVec.setWidth_eq,
      BitVec.getLsbD_ofBool,BitVec.getLsbD_and,BitVec.getLsbD_not,busy]
    simp
  refine ⟨fin,?_,?_⟩
  · rw [step_seiryu]
    simp [Exunit_ldst.transition_function,store,full,LeanRTLIL.pack,LeanRTLIL.packAux]
  · rw [step_sb]
    have h : Storebuf.out_sb_full s.sb = true := by
      change (BitVec.ofBool (Storebuf.out_sb_full s.sb)).getLsbD 0 = true at full
      simpa using full
    exact Buffer.overwrite_head s.sb (sbInput s i) hr fin h

/-- info: 'FullTrace.overwrite_while_waiting' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms overwrite_while_waiting

end FullTrace
