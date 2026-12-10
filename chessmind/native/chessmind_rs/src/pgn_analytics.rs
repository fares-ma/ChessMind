use std::collections::HashMap;
use crate::pos_cache::escape_json;

/// Lightweight zero-dependency batch PGN & online account analytics engine.
/// Input format: newline-delimited TSV rows:
/// `white\tblack\twhite_elo\tblack_elo\tresult\teco\topening_name\ttime_class\tdate\tmove_count`
pub fn analyze_games_tsv_json(tsv: &str, username: &str) -> String {
    let me = username.trim().to_ascii_lowercase();
    let mut recent_wins: i32 = 0;
    let mut recent_draws: i32 = 0;
    let mut recent_losses: i32 = 0;
    let mut cur_streak: i32 = 0;
    let mut longest_win_streak: i32 = 0;

    #[derive(Default)]
    struct OpAcc {
        eco: String,
        name: String,
        side: &'static str,
        games: i32,
        wins: i32,
        draws: i32,
        losses: i32,
    }
    #[derive(Default)]
    struct RivalAcc {
        name: String,
        games: i32,
        wins: i32,
        draws: i32,
        losses: i32,
        elo_sum: i64,
        elo_cnt: i32,
    }
    struct BestWin {
        opp: String,
        opp_elo: i32,
        opening: String,
        date: String,
        time_class: String,
        row_idx: usize,
    }
    struct Highlight {
        kind: &'static str,
        title_ar: String,
        title_en: String,
        sub_ar: String,
        sub_en: String,
        row_idx: usize,
    }

    let mut openings: HashMap<String, OpAcc> = HashMap::new();
    let mut rivals: HashMap<String, RivalAcc> = HashMap::new();
    let mut best_wins: Vec<BestWin> = Vec::new();
    let mut fastest_win: Option<(i32, String, usize)> = None;
    let mut longest_win: Option<(i32, String, usize)> = None;

    for (idx, line) in tsv.lines().enumerate() {
        if line.trim().is_empty() {
            continue;
        }
        let cols: Vec<&str> = line.split('\t').collect();
        if cols.len() < 10 {
            continue;
        }
        let white = cols[0].trim();
        let black = cols[1].trim();
        let w_elo = cols[2].trim().parse::<i32>().unwrap_or(0);
        let b_elo = cols[3].trim().parse::<i32>().unwrap_or(0);
        let result = cols[4].trim();
        let eco = cols[5].trim();
        let opening = if cols[6].trim().is_empty() { "Unknown Opening" } else { cols[6].trim() };
        let time_class = cols[7].trim();
        let date = cols[8].trim();
        let move_count = cols[9].trim().parse::<i32>().unwrap_or(0);

        let is_white = !me.is_empty() && white.to_ascii_lowercase() == me;
        let is_black = !me.is_empty() && black.to_ascii_lowercase() == me;
        if !me.is_empty() && !is_white && !is_black {
            continue;
        }
        let side = if is_black { "black" } else { "white" };
        let (opp_name, opp_elo) = if side == "white" {
            (black, b_elo)
        } else {
            (white, w_elo)
        };

        let outcome = match (side, result) {
            ("white", "1-0") | ("black", "0-1") => 1,
            ("white", "0-1") | ("black", "1-0") => -1,
            (_, "1/2-1/2") => 0,
            _ => continue,
        };

        match outcome {
            1 => {
                recent_wins += 1;
                cur_streak += 1;
                if cur_streak > longest_win_streak {
                    longest_win_streak = cur_streak;
                }
                if opp_elo > 0 {
                    best_wins.push(BestWin {
                        opp: opp_name.to_string(),
                        opp_elo,
                        opening: opening.to_string(),
                        date: date.to_string(),
                        time_class: time_class.to_string(),
                        row_idx: idx,
                    });
                }
                if move_count >= 6 && move_count <= 25 {
                    if fastest_win.as_ref().map(|x| move_count < x.0).unwrap_or(true) {
                        fastest_win = Some((move_count, opp_name.to_string(), idx));
                    }
                }
                if move_count >= 50 {
                    if longest_win.as_ref().map(|x| move_count > x.0).unwrap_or(true) {
                        longest_win = Some((move_count, opp_name.to_string(), idx));
                    }
                }
            }
            0 => {
                recent_draws += 1;
                cur_streak = 0;
            }
            _ => {
                recent_losses += 1;
                cur_streak = 0;
            }
        }

        let op_key = format!("{}|{}", side, opening.to_ascii_lowercase());
        let acc = openings.entry(op_key).or_insert_with(|| OpAcc {
            eco: eco.to_string(),
            name: opening.to_string(),
            side,
            ..Default::default()
        });
        acc.games += 1;
        match outcome {
            1 => acc.wins += 1,
            0 => acc.draws += 1,
            _ => acc.losses += 1,
        }

        if !opp_name.is_empty() {
            let r_key = opp_name.to_ascii_lowercase();
            let racc = rivals.entry(r_key).or_insert_with(|| RivalAcc {
                name: opp_name.to_string(),
                ..Default::default()
            });
            racc.games += 1;
            match outcome {
                1 => racc.wins += 1,
                0 => racc.draws += 1,
                _ => racc.losses += 1,
            }
            if opp_elo > 0 {
                racc.elo_sum += opp_elo as i64;
                racc.elo_cnt += 1;
            }
        }
    }

    let mut op_list: Vec<OpAcc> = openings.into_values().collect();
    op_list.sort_by(|a, b| b.games.cmp(&a.games).then_with(|| a.name.cmp(&b.name)));

    let mut strongest: Option<&OpAcc> = None;
    let mut weakest: Option<&OpAcc> = None;
    let mut qualifying_openings = 0usize;
    for op in &op_list {
        if op.games < 2 {
            continue;
        }
        qualifying_openings += 1;
        let wr = (op.wins as f64 + 0.5 * op.draws as f64) / (op.games as f64);
        if strongest
            .map(|s| wr > (s.wins as f64 + 0.5 * s.draws as f64) / (s.games as f64))
            .unwrap_or(true)
        {
            strongest = Some(op);
        }
        if weakest
            .map(|w| wr < (w.wins as f64 + 0.5 * w.draws as f64) / (w.games as f64))
            .unwrap_or(true)
        {
            weakest = Some(op);
        }
    }
    if qualifying_openings < 2 {
        weakest = None;
    }

    let mut rival_list: Vec<RivalAcc> = rivals.into_values().filter(|r| r.games >= 2).collect();
    rival_list.sort_by(|a, b| b.games.cmp(&a.games).then_with(|| a.name.cmp(&b.name)));
    rival_list.truncate(8);

    best_wins.sort_by(|a, b| b.opp_elo.cmp(&a.opp_elo));
    best_wins.truncate(5);

    let mut highlights: Vec<Highlight> = Vec::new();
    if let Some(bw) = best_wins.first() {
        highlights.push(Highlight {
            kind: "best_win",
            title_ar: format!("أقوى فوز ضد {} ({})", bw.opp, bw.opp_elo),
            title_en: format!("Top Win vs {} ({})", bw.opp, bw.opp_elo),
            sub_ar: format!("افتتاح {} • {}", bw.opening, bw.time_class),
            sub_en: format!("{} • {}", bw.opening, bw.time_class),
            row_idx: bw.row_idx,
        });
    }
    if let Some((mc, opp, ridx)) = fastest_win {
        highlights.push(Highlight {
            kind: "miniature",
            title_ar: format!("فوز خاطف في {} نقلة!", mc),
            title_en: format!("Crushing {}-Move Miniature!", mc),
            sub_ar: format!("ضد {}", opp),
            sub_en: format!("Against {}", opp),
            row_idx: ridx,
        });
    }
    if let Some((mc, opp, ridx)) = longest_win {
        highlights.push(Highlight {
            kind: "marathon",
            title_ar: format!("انتصار ماراثوني ({} نقلة)", mc),
            title_en: format!("Endgame Marathon Win ({} moves)", mc),
            sub_ar: format!("تفوق صبور ضد {}", opp),
            sub_en: format!("Patient endgame grind vs {}", opp),
            row_idx: ridx,
        });
    }

    let total_games = recent_wins + recent_draws + recent_losses;
    let weak_loss_ratio = weakest
        .map(|w| (w.losses as f64) / (w.games.max(1) as f64))
        .unwrap_or(0.35);
    let expected_elo_gain_90d = if total_games == 0 {
        110
    } else {
        (75.0 + weak_loss_ratio * 140.0).round() as i32
    };

    let fmt_op = |op: &OpAcc| -> String {
        let wr = if op.games > 0 {
            (op.wins as f64 + 0.5 * op.draws as f64) / (op.games as f64)
        } else {
            0.0
        };
        let impact = (wr - 0.5) * (op.games as f64) * 16.0;
        format!(
            "{{\"eco\":\"{}\",\"name\":\"{}\",\"side\":\"{}\",\"games\":{},\"wins\":{},\"draws\":{},\"losses\":{},\"win_rate\":{:.3},\"elo_impact\":{:.1}}}",
            escape_json(&op.eco),
            escape_json(&op.name),
            op.side,
            op.games,
            op.wins,
            op.draws,
            op.losses,
            wr,
            impact
        )
    };

    let ops_json: Vec<String> = op_list.iter().take(18).map(fmt_op).collect();
    let rivals_json: Vec<String> = rival_list
        .iter()
        .map(|r| {
            let avg = if r.elo_cnt > 0 {
                (r.elo_sum / r.elo_cnt as i64) as i32
            } else {
                0
            };
            format!(
                "{{\"opponent\":\"{}\",\"games\":{},\"wins\":{},\"draws\":{},\"losses\":{},\"avg_elo\":{}}}",
                escape_json(&r.name),
                r.games,
                r.wins,
                r.draws,
                r.losses,
                avg
            )
        })
        .collect();
    let bw_json: Vec<String> = best_wins
        .iter()
        .map(|b| {
            format!(
                "{{\"opponent\":\"{}\",\"rating\":{},\"opening\":\"{}\",\"date\":\"{}\",\"time_class\":\"{}\",\"row_index\":{}}}",
                escape_json(&b.opp),
                b.opp_elo,
                escape_json(&b.opening),
                escape_json(&b.date),
                escape_json(&b.time_class),
                b.row_idx
            )
        })
        .collect();
    let hl_json: Vec<String> = highlights
        .iter()
        .map(|h| {
            format!(
                "{{\"kind\":\"{}\",\"title_ar\":\"{}\",\"title_en\":\"{}\",\"subtitle_ar\":\"{}\",\"subtitle_en\":\"{}\",\"row_index\":{}}}",
                h.kind,
                escape_json(&h.title_ar),
                escape_json(&h.title_en),
                escape_json(&h.sub_ar),
                escape_json(&h.sub_en),
                h.row_idx
            )
        })
        .collect();

    format!(
        "{{\"recent_wins\":{},\"recent_draws\":{},\"recent_losses\":{},\"longest_win_streak\":{},\"expected_elo_gain_90d\":{},\"strongest_opening\":{},\"weakest_opening\":{},\"opening_stats\":[{}],\"rivals\":[{}],\"best_wins\":[{}],\"highlights\":[{}]}}",
        recent_wins,
        recent_draws,
        recent_losses,
        longest_win_streak,
        expected_elo_gain_90d,
        strongest.map(fmt_op).unwrap_or_else(|| "null".to_string()),
        weakest.map(fmt_op).unwrap_or_else(|| "null".to_string()),
        ops_json.join(","),
        rivals_json.join(","),
        bw_json.join(","),
        hl_json.join(","),
    )
}
