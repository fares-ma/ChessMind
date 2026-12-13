mod boss_engine;
mod move_coach;
mod pgn_analytics;
mod pos_cache;

use std::ffi::{CStr, CString};
use std::os::raw::c_char;

fn str_from_ptr<'a>(ptr: *const c_char) -> &'a str {
    if ptr.is_null() {
        return "";
    }
    unsafe { CStr::from_ptr(ptr).to_str().unwrap_or("") }
}

fn into_c_ptr(s: String) -> *mut c_char {
    match CString::new(s) {
        Ok(cs) => cs.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

fn ffi_string<F: FnOnce() -> String>(f: F) -> *mut c_char {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
        Ok(s) => into_c_ptr(s),
        Err(_) => std::ptr::null_mut(),
    }
}

fn ffi_opt_string<F: FnOnce() -> Option<String>>(f: F) -> *mut c_char {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
        Ok(Some(s)) => into_c_ptr(s),
        _ => std::ptr::null_mut(),
    }
}

fn ffi_i32<F: FnOnce() -> i32>(f: F) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)).unwrap_or(-1)
}

#[no_mangle]
pub extern "C" fn cm_abi_version() -> i32 {
    1
}

#[no_mangle]
pub extern "C" fn cm_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| unsafe {
            let _ = CString::from_raw(ptr);
        }));
    }
}

#[no_mangle]
pub extern "C" fn cm_cache_open(path_utf8: *const c_char) -> i32 {
    ffi_i32(|| pos_cache::open_cache(str_from_ptr(path_utf8)))
}

#[no_mangle]
pub extern "C" fn cm_cache_get(fen_utf8: *const c_char) -> *mut c_char {
    ffi_opt_string(|| pos_cache::get_cached(str_from_ptr(fen_utf8)))
}

#[no_mangle]
pub extern "C" fn cm_cache_put(
    fen_utf8: *const c_char,
    eval_cp: i32,
    has_eval: i32,
    mate_in: i32,
    has_mate: i32,
    best_move_utf8: *const c_char,
    pv_utf8: *const c_char,
    depth: i32,
) -> i32 {
    ffi_i32(|| {
        pos_cache::put_cached(
            str_from_ptr(fen_utf8),
            eval_cp,
            has_eval != 0,
            mate_in,
            has_mate != 0,
            str_from_ptr(best_move_utf8),
            str_from_ptr(pv_utf8),
            depth.clamp(0, 255) as u8,
        )
    })
}

#[no_mangle]
pub extern "C" fn cm_cache_flush() -> i32 {
    ffi_i32(pos_cache::flush_cache)
}

#[no_mangle]
pub extern "C" fn cm_cache_stats() -> *mut c_char {
    ffi_string(pos_cache::cache_stats_json)
}

#[no_mangle]
#[allow(clippy::too_many_arguments)]
pub extern "C" fn cm_analyze_move(
    fen_before_utf8: *const c_char,
    move_uci_utf8: *const c_char,
    best_move_uci_utf8: *const c_char,
    eval_before_cp: i32,
    has_eval_before: i32,
    mate_before: i32,
    has_mate_before: i32,
    eval_after_cp: i32,
    has_eval_after: i32,
    mate_after: i32,
    has_mate_after: i32,
    is_book: i32,
) -> *mut c_char {
    ffi_string(|| {
        move_coach::analyze_move_json(
            str_from_ptr(fen_before_utf8),
            str_from_ptr(move_uci_utf8),
            str_from_ptr(best_move_uci_utf8),
            eval_before_cp,
            has_eval_before != 0,
            mate_before,
            has_mate_before != 0,
            eval_after_cp,
            has_eval_after != 0,
            mate_after,
            has_mate_after != 0,
            is_book != 0,
        )
    })
}

#[no_mangle]
pub extern "C" fn cm_analyze_games_tsv(
    tsv_utf8: *const c_char,
    username_utf8: *const c_char,
) -> *mut c_char {
    ffi_string(|| {
        pgn_analytics::analyze_games_tsv_json(
            str_from_ptr(tsv_utf8),
            str_from_ptr(username_utf8),
        )
    })
}

#[no_mangle]
pub extern "C" fn cm_boss_init_stage(
    stage_utf8: *const c_char,
    difficulty_utf8: *const c_char,
) -> *mut c_char {
    ffi_string(|| {
        boss_engine::init_stage_json(str_from_ptr(stage_utf8), str_from_ptr(difficulty_utf8))
    })
}

#[no_mangle]
pub extern "C" fn cm_boss_legal_actions(state_json_utf8: *const c_char) -> *mut c_char {
    ffi_string(|| boss_engine::legal_actions_json(str_from_ptr(state_json_utf8)))
}

#[no_mangle]
pub extern "C" fn cm_boss_apply_action(
    state_json_utf8: *const c_char,
    action_json_utf8: *const c_char,
) -> *mut c_char {
    ffi_string(|| {
        boss_engine::apply_action_json(
            str_from_ptr(state_json_utf8),
            str_from_ptr(action_json_utf8),
        )
    })
}

#[no_mangle]
pub extern "C" fn cm_boss_best_move(
    state_json_utf8: *const c_char,
    difficulty_utf8: *const c_char,
    time_budget_ms: i32,
) -> *mut c_char {
    ffi_string(|| {
        boss_engine::best_move_json(
            str_from_ptr(state_json_utf8),
            str_from_ptr(difficulty_utf8),
            time_budget_ms,
        )
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_position_cache_roundtrip() {
        let tmp = std::env::temp_dir().join("chessmind_rs_test_cache.bin");
        let _ = std::fs::remove_file(&tmp);
        assert_eq!(pos_cache::open_cache(tmp.to_str().unwrap()), 0);
        assert_eq!(
            pos_cache::put_cached(
                "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
                32,
                true,
                0,
                false,
                "c7c5",
                "c7c5 g1f3",
                14
            ),
            1
        );
        let hit = pos_cache::get_cached("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 5 9");
        assert!(hit.is_some());
        assert!(hit.unwrap().contains("\"best_move\":\"c7c5\""));
        assert!(pos_cache::flush_cache() >= 1);
        assert_eq!(pos_cache::open_cache(tmp.to_str().unwrap()), 1);
        let _ = std::fs::remove_file(&tmp);
    }

    #[test]
    fn test_move_coach_fork_and_blunder() {
        // Knight fork on c7 attacking Black King e8 and Rook a8!
        let fen = "r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1";
        let res = move_coach::analyze_move_json(
            fen, "d5c7", "d5c7", 150, true, 0, false, 650, true, 0, false, false,
        );
        assert!(res.contains("\"fork\""), "Expected fork motif: {}", res);
        assert!(res.contains("\"great\"") || res.contains("\"best\""), "Unexpected class: {}", res);

        // Blunder leaving Queen hanging
        let res2 = move_coach::analyze_move_json(
            "4k3/8/8/3r4/8/8/4Q3/4K3 w - - 0 1",
            "e2d3",
            "e2e4",
            400,
            true,
            0,
            false,
            -500,
            true,
            0,
            false,
            false,
        );
        assert!(res2.contains("\"blunder\""), "Expected blunder: {}", res2);
    }

    #[test]
    fn test_pgn_batch_analytics() {
        let tsv = "Fares\tRival1\t1500\t1620\t1-0\tB20\tSicilian Defense\trapid\t2026-11-01\t20\n\
                   Rival1\tFares\t1610\t1510\t0-1\tC50\tItalian Game\trapid\t2026-11-02\t55\n\
                   Fares\tOther\t1520\t1480\t0-1\tB20\tSicilian Defense\tblitz\t2026-11-03\t30\n";
        let out = pgn_analytics::analyze_games_tsv_json(tsv, "fares");
        assert!(out.contains("\"recent_wins\":2"));
        assert!(out.contains("\"longest_win_streak\":2"));
        assert!(out.contains("\"opponent\":\"Rival1\""));
        assert!(out.contains("\"kind\":\"miniature\""));
    }
}
