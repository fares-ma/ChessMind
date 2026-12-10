"""Self-contained interactive HTML5 game viewer for /g/{share_id}."""

from __future__ import annotations

import html
import io
import json

import chess
import chess.pgn


def render_shared_game_html(game_row: dict[str, object]) -> str:
    title = str(game_row.get("title") or "ChessMind Shared Game")
    white = str(game_row.get("white") or "White")
    black = str(game_row.get("black") or "Black")
    result = str(game_row.get("result") or "*")
    pgn_raw = str(game_row.get("pgn") or "")
    w_acc = game_row.get("white_accuracy")
    b_acc = game_row.get("black_accuracy")

    fens: list[str] = []
    sans: list[str] = []
    last_moves: list[list[str] | None] = [None]

    parsed = chess.pgn.read_game(io.StringIO(pgn_raw))
    board = parsed.board() if parsed is not None else chess.Board()
    fens.append(board.fen())
    if parsed is not None:
        for mv in parsed.mainline_moves():
            try:
                san = board.san(mv)
                board.push(mv)
            except ValueError:
                break
            sans.append(san)
            last_moves.append([chess.square_name(mv.from_square), chess.square_name(mv.to_square)])
            fens.append(board.fen())

    payload_json = (
        json.dumps(
            {"fens": fens, "sans": sans, "lastMoves": last_moves, "pgn": pgn_raw},
            ensure_ascii=False,
        )
        .replace("&", "\\u0026")
        .replace("<", "\\u003c")
        .replace(">", "\\u003e")
        .replace("\u2028", "\\u2028")
        .replace("\u2029", "\\u2029")
    )

    acc_badges = ""
    if w_acc is not None or b_acc is not None:
        w_txt = f"{float(w_acc):.1f}%" if w_acc is not None else "—"
        b_txt = f"{float(b_acc):.1f}%" if b_acc is not None else "—"
        acc_badges = (
            f'<div class="acc-row">'
            f'<span>⬜ Accuracy: <strong>{html.escape(w_txt)}</strong></span>'
            f'<span>⬛ Accuracy: <strong>{html.escape(b_txt)}</strong></span>'
            f'</div>'
        )

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>{html.escape(title)} · ChessMind</title>
  <style>
    :root {{
      --bg: #f7f5f0; --card: #ffffff; --ink: #171717; --muted: #6b7280;
      --border: #e5e2db; --accent: #ff6b2b; --light-sq: #f0d9b5; --dark-sq: #b58863;
      --hi: rgba(255, 196, 0, 0.45);
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: var(--bg); color: var(--ink); padding: 16px;
    }}
    .wrap {{ max-width: 820px; margin: 0 auto; }}
    .card {{
      background: var(--card); border: 1px solid var(--border); border-radius: 18px;
      padding: 16px; box-shadow: 0 4px 18px rgba(0,0,0,0.04);
    }}
    .brand {{ font-size: 12px; font-weight: 700; color: var(--accent); letter-spacing: .04em; text-transform: uppercase; }}
    h1 {{ margin: 4px 0 6px; font-size: 20px; }}
    .players {{ display: flex; justify-content: space-between; gap: 12px; flex-wrap: wrap; color: var(--muted); font-size: 14px; margin-bottom: 12px; }}
    .acc-row {{ display: flex; gap: 14px; flex-wrap: wrap; font-size: 13px; margin-bottom: 12px; background: #faf9f6; padding: 8px 12px; border-radius: 10px; border: 1px solid var(--border); }}
    .grid {{ display: grid; grid-template-columns: minmax(260px, 420px) 1fr; gap: 16px; align-items: start; }}
    @media (max-width: 720px) {{ .grid {{ grid-template-columns: 1fr; }} }}
    .board {{
      display: grid; grid-template-columns: repeat(8, 1fr); aspect-ratio: 1/1;
      border-radius: 10px; overflow: hidden; border: 1px solid var(--border); user-select: none;
    }}
    .sq {{
      display: flex; align-items: center; justify-content: center;
      font-size: clamp(22px, 5vw, 36px); line-height: 1; position: relative;
    }}
    .sq.light {{ background: var(--light-sq); }}
    .sq.dark {{ background: var(--dark-sq); }}
    .sq.hi::after {{ content: ""; position: absolute; inset: 0; background: var(--hi); pointer-events: none; }}
    .controls {{ display: flex; gap: 8px; flex-wrap: wrap; margin-top: 10px; }}
    button {{
      border: 1px solid var(--border); background: #fff; color: var(--ink);
      border-radius: 10px; padding: 8px 12px; font-weight: 600; cursor: pointer; font-size: 13px;
    }}
    button.primary {{ background: var(--accent); color: #fff; border-color: var(--accent); }}
    .moves {{
      max-height: 360px; overflow-y: auto; display: flex; flex-wrap: wrap; gap: 6px;
      align-content: flex-start; padding: 10px; background: #faf9f6; border-radius: 12px; border: 1px solid var(--border);
    }}
    .mv {{
      padding: 4px 8px; border-radius: 7px; font-size: 13px; cursor: pointer; background: #fff; border: 1px solid var(--border);
    }}
    .mv.active {{ background: var(--accent); color: #fff; border-color: var(--accent); font-weight: 700; }}
  </style>
</head>
<body>
  <div class="wrap">
    <div class="card">
      <div class="brand">ChessMind Interactive Replay</div>
      <h1>{html.escape(title)}</h1>
      <div class="players">
        <span><strong>{html.escape(white)}</strong> vs <strong>{html.escape(black)}</strong></span>
        <span>Result: <strong>{html.escape(result)}</strong></span>
      </div>
      {acc_badges}
      <div class="grid">
        <div>
          <div id="board" class="board"></div>
          <div class="controls">
            <button onclick="go(0)">|&lt;</button>
            <button onclick="go(ply-1)">&lt; Prev</button>
            <button class="primary" onclick="go(ply+1)">Next &gt;</button>
            <button onclick="go(DATA.fens.length-1)">&gt;|</button>
            <button onclick="flipped=!flipped;render()">Flip</button>
            <button onclick="copyPgn()">Copy PGN</button>
          </div>
        </div>
        <div id="moves" class="moves"></div>
      </div>
    </div>
  </div>
  <script>
    const DATA = {payload_json};
    const GLYPHS = {{
      'K':'♔','Q':'♕','R':'♖','B':'♗','N':'♘','P':'♙',
      'k':'♚','q':'♛','r':'♜','b':'♝','n':'♞','p':'♟'
    }};
    let ply = DATA.fens.length - 1;
    let flipped = false;
    function go(n) {{
      ply = Math.max(0, Math.min(DATA.fens.length - 1, n));
      render();
    }}
    function parseBoard(fen) {{
      const rows = fen.split(' ')[0].split('/');
      const grid = [];
      for (const r of rows) {{
        const row = [];
        for (const ch of r) {{
          if (ch >= '1' && ch <= '8') {{
            for (let i = 0; i < parseInt(ch, 10); i++) row.push('');
          }} else row.push(ch);
        }}
        grid.push(row);
      }}
      return grid;
    }}
    function render() {{
      const bEl = document.getElementById('board');
      const mEl = document.getElementById('moves');
      const grid = parseBoard(DATA.fens[ply]);
      const lm = DATA.lastMoves[ply];
      const files = 'abcdefgh';
      bEl.innerHTML = '';
      for (let vr = 0; vr < 8; vr++) {{
        for (let vc = 0; vc < 8; vc++) {{
          const r = flipped ? 7 - vr : vr;
          const c = flipped ? 7 - vc : vc;
          const sqName = files[c] + (8 - r);
          const isLight = (r + c) % 2 === 0;
          const div = document.createElement('div');
          div.className = 'sq ' + (isLight ? 'light' : 'dark') + ((lm && (lm[0] === sqName || lm[1] === sqName)) ? ' hi' : '');
          const p = grid[r][c];
          if (p) {{
            div.textContent = GLYPHS[p] || p;
            div.style.color = p === p.toUpperCase() ? '#ffffff' : '#161616';
            div.style.textShadow = p === p.toUpperCase() ? '0 1px 2px rgba(0,0,0,0.65)' : 'none';
          }}
          bEl.appendChild(div);
        }}
      }}
      mEl.innerHTML = '';
      DATA.sans.forEach((san, idx) => {{
        const chip = document.createElement('span');
        const moveNo = Math.floor(idx / 2) + 1;
        chip.textContent = (idx % 2 === 0 ? moveNo + '. ' : '') + san;
        chip.className = 'mv' + (ply === idx + 1 ? ' active' : '');
        chip.onclick = () => go(idx + 1);
        mEl.appendChild(chip);
      }});
    }}
    function copyPgn() {{
      if (navigator.clipboard) navigator.clipboard.writeText(DATA.pgn);
    }}
    window.addEventListener('keydown', (e) => {{
      if (e.key === 'ArrowLeft') go(ply - 1);
      if (e.key === 'ArrowRight') go(ply + 1);
    }});
    render();
  </script>
</body>
</html>"""
