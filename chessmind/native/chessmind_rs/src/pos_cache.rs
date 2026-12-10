use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{BufReader, BufWriter, Read, Write};
use std::path::PathBuf;
use std::sync::Mutex;

const MAGIC: &[u8; 4] = b"CMPC";
const VERSION: u32 = 2;
const MAX_ENTRIES: usize = 32_768;

#[derive(Clone, Debug)]
pub struct CachedEval {
    pub key2: u64,
    pub eval_cp: i32,
    pub has_eval: bool,
    pub mate_in: i32,
    pub has_mate: bool,
    pub depth: u8,
    pub best_move: String,
    pub pv: String,
    pub stamp: u64,
}

struct CacheInner {
    path: Option<PathBuf>,
    entries: HashMap<u64, CachedEval>,
    clock: u64,
    hits: u64,
    misses: u64,
    dirty: bool,
}

impl CacheInner {
    fn new() -> Self {
        Self {
            path: None,
            entries: HashMap::with_capacity(2048),
            clock: 0,
            hits: 0,
            misses: 0,
            dirty: false,
        }
    }
}

static CACHE: Mutex<Option<CacheInner>> = Mutex::new(None);

/// Canonical 4-field FEN 64-bit FNV-1a hash (board, turn, castling, en-passant).
pub fn fen4_hash(fen: &str) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    let mut fields = 0usize;
    let mut in_space = true;
    for b in fen.trim().bytes() {
        if b == b' ' || b == b'\t' {
            if !in_space {
                fields += 1;
                if fields >= 4 {
                    break;
                }
                h ^= b' ' as u64;
                h = h.wrapping_mul(0x100000001b3);
                in_space = true;
            }
        } else {
            in_space = false;
            h ^= b as u64;
            h = h.wrapping_mul(0x100000001b3);
        }
    }
    h
}

/// Secondary 64-bit hash to make 128-bit collision probability negligible.
pub fn fen4_hash_secondary(fen: &str) -> u64 {
    let mut h: u64 = 0x9e3779b97f4a7c15;
    let mut fields = 0usize;
    let mut in_space = true;
    for b in fen.trim().bytes() {
        if b == b' ' || b == b'\t' {
            if !in_space {
                fields += 1;
                if fields >= 4 {
                    break;
                }
                h = h.rotate_left(13) ^ (b' ' as u64);
                h = h.wrapping_mul(0xff51afd7ed558ccd);
                in_space = true;
            }
        } else {
            in_space = false;
            h = h.rotate_left(13) ^ (b as u64);
            h = h.wrapping_mul(0xff51afd7ed558ccd);
        }
    }
    h ^ (h >> 33)
}

fn truncate_utf8_bytes(s: &str, max_bytes: usize) -> String {
    if s.len() <= max_bytes {
        return s.to_string();
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    s[..end].to_string()
}

pub fn open_cache(path_str: &str) -> i32 {
    let mut guard = match CACHE.lock() {
        Ok(g) => g,
        Err(_) => return -1,
    };
    let inner = guard.get_or_insert_with(CacheInner::new);
    let pb = PathBuf::from(path_str);
    inner.path = Some(pb.clone());
    inner.entries.clear();
    inner.dirty = false;

    if let Ok(file) = File::open(&pb) {
        let mut r = BufReader::new(file);
        let mut hdr = [0u8; 12];
        if r.read_exact(&mut hdr).is_ok() && &hdr[0..4] == MAGIC {
            let ver = u32::from_le_bytes([hdr[4], hdr[5], hdr[6], hdr[7]]);
            let count = u32::from_le_bytes([hdr[8], hdr[9], hdr[10], hdr[11]]) as usize;
            if ver == VERSION && count <= MAX_ENTRIES {
                for _ in 0..count {
                    let mut fixed = [0u8; 30];
                    if r.read_exact(&mut fixed).is_err() {
                        break;
                    }
                    let key = u64::from_le_bytes(fixed[0..8].try_into().unwrap());
                    let key2 = u64::from_le_bytes(fixed[8..16].try_into().unwrap());
                    let eval_cp = i32::from_le_bytes(fixed[16..20].try_into().unwrap());
                    let mate_in = i32::from_le_bytes(fixed[20..24].try_into().unwrap());
                    let flags = fixed[24];
                    let depth = fixed[25];
                    let bm_len = u16::from_le_bytes([fixed[26], fixed[27]]) as usize;
                    let pv_len = u16::from_le_bytes([fixed[28], fixed[29]]) as usize;
                    if bm_len > 32 || pv_len > 512 {
                        break;
                    }
                    let mut bm_buf = vec![0u8; bm_len];
                    let mut pv_buf = vec![0u8; pv_len];
                    if r.read_exact(&mut bm_buf).is_err() || r.read_exact(&mut pv_buf).is_err() {
                        break;
                    }
                    inner.clock += 1;
                    inner.entries.insert(
                        key,
                        CachedEval {
                            key2,
                            eval_cp,
                            has_eval: (flags & 1) != 0,
                            mate_in,
                            has_mate: (flags & 2) != 0,
                            depth,
                            best_move: String::from_utf8_lossy(&bm_buf).into_owned(),
                            pv: String::from_utf8_lossy(&pv_buf).into_owned(),
                            stamp: inner.clock,
                        },
                    );
                }
            }
        }
    }
    inner.entries.len() as i32
}

pub fn get_cached(fen: &str) -> Option<String> {
    let key = fen4_hash(fen);
    let key2 = fen4_hash_secondary(fen);
    let mut guard = CACHE.lock().ok()?;
    let inner = guard.get_or_insert_with(CacheInner::new);
    inner.clock += 1;
    let stamp = inner.clock;
    if let Some(entry) = inner.entries.get_mut(&key) {
        if entry.key2 != key2 {
            inner.misses += 1;
            return None;
        }
        entry.stamp = stamp;
        let cloned = entry.clone();
        inner.hits += 1;
        let eval_str = if cloned.has_eval {
            cloned.eval_cp.to_string()
        } else {
            "null".to_string()
        };
        let mate_str = if cloned.has_mate {
            cloned.mate_in.to_string()
        } else {
            "null".to_string()
        };
        return Some(format!(
            "{{\"eval_cp\":{},\"mate_in\":{},\"depth\":{},\"best_move\":\"{}\",\"pv\":\"{}\"}}",
            eval_str,
            mate_str,
            cloned.depth,
            escape_json(&cloned.best_move),
            escape_json(&cloned.pv)
        ));
    }
    inner.misses += 1;
    None
}

pub fn put_cached(
    fen: &str,
    eval_cp: i32,
    has_eval: bool,
    mate_in: i32,
    has_mate: bool,
    best_move: &str,
    pv: &str,
    depth: u8,
) -> i32 {
    let key = fen4_hash(fen);
    let key2 = fen4_hash_secondary(fen);
    let mut guard = match CACHE.lock() {
        Ok(g) => g,
        Err(_) => return -1,
    };
    let inner = guard.get_or_insert_with(CacheInner::new);
    if let Some(existing) = inner.entries.get(&key) {
        if existing.key2 == key2 && existing.depth > depth {
            return 0;
        }
    }
    if inner.entries.len() >= MAX_ENTRIES {
        // Evict oldest ~10%
        let mut stamps: Vec<(u64, u64)> = inner
            .entries
            .iter()
            .map(|(k, v)| (*k, v.stamp))
            .collect();
        stamps.sort_unstable_by_key(|x| x.1);
        for (old_k, _) in stamps.into_iter().take(MAX_ENTRIES / 10) {
            inner.entries.remove(&old_k);
        }
    }
    inner.clock += 1;
    let stamp = inner.clock;
    inner.entries.insert(
        key,
        CachedEval {
            key2,
            eval_cp,
            has_eval,
            mate_in,
            has_mate,
            depth,
            best_move: truncate_utf8_bytes(best_move, 32),
            pv: truncate_utf8_bytes(pv, 512),
            stamp,
        },
    );
    inner.dirty = true;
    1
}

pub fn flush_cache() -> i32 {
    let mut guard = match CACHE.lock() {
        Ok(g) => g,
        Err(_) => return -1,
    };
    let inner = match guard.as_mut() {
        Some(i) => i,
        None => return 0,
    };
    if !inner.dirty {
        return 0;
    }
    let path = match inner.path.clone() {
        Some(p) => p,
        None => return 0,
    };
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let tmp = path.with_extension("tmp");
    let file = match File::create(&tmp) {
        Ok(f) => f,
        Err(_) => return -2,
    };
    let mut w = BufWriter::new(file);
    let count = inner.entries.len().min(MAX_ENTRIES) as u32;
    if w.write_all(MAGIC).is_err()
        || w.write_all(&VERSION.to_le_bytes()).is_err()
        || w.write_all(&count.to_le_bytes()).is_err()
    {
        return -3;
    }
    for (k, v) in inner.entries.iter().take(MAX_ENTRIES) {
        let bm = v.best_move.as_bytes();
        let pv = v.pv.as_bytes();
        let flags: u8 = (if v.has_eval { 1 } else { 0 }) | (if v.has_mate { 2 } else { 0 });
        let mut fixed = [0u8; 30];
        fixed[0..8].copy_from_slice(&k.to_le_bytes());
        fixed[8..16].copy_from_slice(&v.key2.to_le_bytes());
        fixed[16..20].copy_from_slice(&v.eval_cp.to_le_bytes());
        fixed[20..24].copy_from_slice(&v.mate_in.to_le_bytes());
        fixed[24] = flags;
        fixed[25] = v.depth;
        fixed[26..28].copy_from_slice(&(bm.len() as u16).to_le_bytes());
        fixed[28..30].copy_from_slice(&(pv.len() as u16).to_le_bytes());
        if w.write_all(&fixed).is_err() || w.write_all(bm).is_err() || w.write_all(pv).is_err() {
            return -4;
        }
    }
    if w.flush().is_err() {
        return -5;
    }
    if let Ok(inner_file) = w.into_inner() {
        let _ = inner_file.sync_all();
    }
    if fs::rename(&tmp, &path).is_err() {
        let bak = path.with_extension("bak");
        let _ = fs::remove_file(&bak);
        let _ = fs::rename(&path, &bak);
        if fs::rename(&tmp, &path).is_err() {
            if fs::copy(&tmp, &path).is_err() {
                let _ = fs::rename(&bak, &path);
                let _ = fs::remove_file(&tmp);
                return -6;
            }
            let _ = fs::remove_file(&tmp);
        }
        let _ = fs::remove_file(&bak);
    }
    inner.dirty = false;
    count as i32
}

pub fn cache_stats_json() -> String {
    let guard = match CACHE.lock() {
        Ok(g) => g,
        Err(_) => return "{\"entries\":0,\"hits\":0,\"misses\":0}".to_string(),
    };
    match guard.as_ref() {
        Some(inner) => format!(
            "{{\"entries\":{},\"hits\":{},\"misses\":{}}}",
            inner.entries.len(),
            inner.hits,
            inner.misses
        ),
        None => "{\"entries\":0,\"hits\":0,\"misses\":0}".to_string(),
    }
}

pub fn escape_json(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {}
            c => out.push(c),
        }
    }
    out
}
