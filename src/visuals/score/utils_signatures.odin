package score

import "../theory"

staff_measure_end_signatures :: proc(
	sm: ^Staff_Measure,
) -> (
	time_sig: theory.Rational,
	key_sig: i8,
) {
	time_sig =
		(sm.meta.time_sig.num > 0 && sm.meta.time_sig.den > 0) ? sm.meta.time_sig : theory.Rational{4, 4}
	key_sig = sm.meta.key_sig
	for sc in sm.sig_changes {
		if .Time in sc.fields && sc.time_sig.num > 0 && sc.time_sig.den > 0 {
			time_sig = sc.time_sig
		}
		if .Key in sc.fields {
			key_sig = sc.key_sig
		}
	}
	return time_sig, key_sig
}

staff_signature_at :: proc(
	staff: ^Staff,
	anchor: theory.Signature_Anchor,
) -> (
	time_sig: theory.Rational,
	key_sig: i8,
) {
	if staff == nil || anchor.measure < 0 || anchor.measure >= len(staff.measures) {
		return {4, 4}, 0
	}
	sm := &staff.measures[anchor.measure]
	time_sig =
		(sm.meta.time_sig.num > 0 && sm.meta.time_sig.den > 0) ? sm.meta.time_sig : theory.Rational{4, 4}
	key_sig = sm.meta.key_sig
	if anchor.beat.num > 0 && anchor.beat.den > 0 {
		b := theory.rational_reduce(anchor.beat)
		for sc in sm.sig_changes {
			if theory.rational_cmp(sc.anchor.beat, b) > 0 {
				break
			}
			if .Time in sc.fields && sc.time_sig.num > 0 && sc.time_sig.den > 0 {
				time_sig = sc.time_sig
			}
			if .Key in sc.fields {
				key_sig = sc.key_sig
			}
		}
	}
	return time_sig, key_sig
}

score_signature_at :: proc(
	s: ^Score,
	anchor: theory.Signature_Anchor,
) -> (
	time_sig: theory.Rational,
	key_sig: i8,
) {
	if s != nil {
		for &part in s.parts {
			for &staff in part.staves {
				if anchor.measure >= 0 && anchor.measure < len(staff.measures) {
					return staff_signature_at(&staff, anchor)
				}
			}
		}
	}
	return {4, 4}, 0
}

insert_or_update_measure_sig_change :: proc(
	sm: ^Staff_Measure,
	change: theory.Signature_Change,
) -> bool {
	if sm == nil || change.fields == {} || change.anchor.beat.num <= 0 || change.anchor.beat.den <= 0 {
		return false
	}
	b := theory.rational_reduce(change.anchor.beat)
	for &existing, idx in sm.sig_changes {
		cmp := theory.rational_cmp(existing.anchor.beat, b)
		if cmp == 0 {
			changed := false
			if .Time in change.fields {
				if !(.Time in existing.fields) || existing.time_sig != change.time_sig {
					existing.fields += {.Time}
					existing.time_sig = change.time_sig
					changed = true
				}
			}
			if .Key in change.fields {
				if !(.Key in existing.fields) || existing.key_sig != change.key_sig {
					existing.fields += {.Key}
					existing.key_sig = change.key_sig
					changed = true
				}
			}
			return changed
		}
		if cmp > 0 {
			ins := change
			ins.anchor.beat = b
			inject_at(&sm.sig_changes, idx, ins)
			return true
		}
	}
	ins := change
	ins.anchor.beat = b
	append(&sm.sig_changes, ins)
	return true
}
