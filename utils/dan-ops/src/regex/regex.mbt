priv suberror RegexError {
  Invalid(String)
}

priv enum ClassItem {
  Literal(Char)
  Range(Char, Char)
  Digit(Bool)
  Word(Bool)
  Space(Bool)
}

priv struct CharSet {
  negate : Bool
  items : Array[ClassItem]
}

priv enum Matcher {
  Any
  Literal(Char)
  Set(CharSet)
}

priv enum Node {
  Empty
  Char(Matcher)
  StartAnchor
  EndAnchor
  Concat(Array[Node])
  Alt(Array[Node])
  Repeat(Node, Int, Int?, Bool)
}

priv enum Op {
  Match
  Char(Matcher)
  Split
  Jump
  StartAnchor
  EndAnchor
}

priv struct Inst {
  op : Op
  out1 : Int
  out2 : Int
}

priv struct Frag {
  start : Int
  hole : Int
}

priv struct Parser {
  chars : Array[Char]
  mut pos : Int
}

priv struct Compiler {
  insts : Array[Inst]
}

pub struct Regex {
  priv insts : Array[Inst]
  priv start_pc : Int
  priv ignore_case : Bool
  priv dot_all : Bool
}

pub(all) struct ParsedRule {
  pattern : String
  is_regex : Bool
  flags : String
}

pub(all) struct CompiledRule {
  raw : String
  pattern : String
  is_regex : Bool
  regex : Regex?
  literal_lower : String
  invalid_regex : Bool
}

fn is_space_char(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '\n' ||
  c == '\r' ||
  c == '\u{000B}' ||
  c == '\u{000C}' ||
  c == '\u{00A0}' ||
  c == '\u{2028}' ||
  c == '\u{2029}' ||
  c == '\u{FEFF}' ||
  c.is_whitespace()
}

fn is_ascii_digit_char(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

fn is_ascii_lower_char(c : Char) -> Bool {
  c >= 'a' && c <= 'z'
}

fn ascii_lower_char(c : Char) -> Char {
  if c >= 'A' && c <= 'Z' {
    (c.to_int() + 32).unsafe_to_char()
  } else {
    c
  }
}

fn ascii_lower_string(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    sb.write_char(ascii_lower_char(c))
  }
  sb.to_string()
}

fn slice_string(chars : Array[Char], start : Int, end : Int) -> String {
  let sb = StringBuilder()
  for i in start..<end {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

fn escape_literal_char(c : Char) -> Char {
  match c {
    'n' => '\n'
    'r' => '\r'
    't' => '\t'
    'f' => '\u{000C}'
    'v' => '\u{000B}'
    '0' => '\u{0000}'
    _ => c
  }
}

fn class_item_matches(item : ClassItem, c : Char, icase : Bool) -> Bool {
  match item {
    Literal(l) =>
      if icase {
        c.to_ascii_lowercase() == l.to_ascii_lowercase()
      } else {
        c == l
      }
    Range(lo, hi) => {
      if c >= lo && c <= hi {
        true
      } else if icase {
        let lc = c.to_ascii_lowercase()
        let uc = c.to_ascii_uppercase()
        (lc >= lo && lc <= hi) || (uc >= lo && uc <= hi)
      } else {
        false
      }
    }
    Digit(want) => c.is_ascii_digit() == want
    Word(want) =>
      (c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_') == want
    Space(want) => is_space_char(c) == want
  }
}

fn matcher_matches(
  m : Matcher,
  c : Char,
  icase : Bool,
  dot_all : Bool,
) -> Bool {
  match m {
    Any => dot_all || c != '\n'
    Literal(l) =>
      if icase {
        c.to_ascii_lowercase() == l.to_ascii_lowercase()
      } else {
        c == l
      }
    Set(set) => {
      let mut hit = false
      for item in set.items {
        if class_item_matches(item, c, icase) {
          hit = true
          break
        }
      }
      if set.negate {
        !hit
      } else {
        hit
      }
    }
  }
}

fn Parser::peek(self : Parser) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

fn parse_digits(p : Parser) -> Int? {
  let start = p.pos
  let mut value = 0
  while p.pos < p.chars.length() && is_ascii_digit_char(p.chars[p.pos]) {
    let digit = p.chars[p.pos].to_int() - 48
    if value > 1000000 {
      value = 1000000
    } else {
      value = value * 10 + digit
    }
    p.pos += 1
  }
  if p.pos == start {
    None
  } else {
    Some(value)
  }
}

fn try_parse_quantifier(p : Parser) -> (Int, Int?, Bool)? raise {
  let c = match p.peek() {
    None => return None
    Some(v) => v
  }
  let (min, max) : (Int, Int?) = match c {
    '*' => {
      p.pos += 1
      (0, None)
    }
    '+' => {
      p.pos += 1
      (1, None)
    }
    '?' => {
      p.pos += 1
      (0, Some(1))
    }
    '{' => {
      let save = p.pos
      p.pos += 1
      let first = parse_digits(p)
      match first {
        None => {
          p.pos = save
          return None
        }
        Some(mn) => {
          if p.pos < p.chars.length() && p.chars[p.pos] == '}' {
            p.pos += 1
            (mn, Some(mn))
          } else if p.pos < p.chars.length() && p.chars[p.pos] == ',' {
            p.pos += 1
            if p.pos < p.chars.length() && p.chars[p.pos] == '}' {
              p.pos += 1
              (mn, None)
            } else {
              let second = parse_digits(p)
              match second {
                Some(mx) if p.pos < p.chars.length() &&
                  p.chars[p.pos] == '}' => {
                  if mx < mn {
                    raise RegexError::Invalid(
                      "numbers out of order in {} quantifier",
                    )
                  }
                  p.pos += 1
                  (mn, Some(mx))
                }
                _ => {
                  p.pos = save
                  return None
                }
              }
            }
          } else {
            p.pos = save
            return None
          }
        }
      }
    }
    _ => return None
  }
  let mut greedy = true
  if p.pos < p.chars.length() && p.chars[p.pos] == '?' {
    p.pos += 1
    greedy = false
  }
  Some((min, max, greedy))
}

fn parse_escape_atom(p : Parser) -> Node raise {
  p.pos += 1
  if p.pos >= p.chars.length() {
    raise RegexError::Invalid("trailing backslash")
  }
  let c = p.chars[p.pos]
  p.pos += 1
  match c {
    'd' => Node::Char(Matcher::Set({ negate: false, items: [Digit(true)] }))
    'D' => Node::Char(Matcher::Set({ negate: false, items: [Digit(false)] }))
    'w' => Node::Char(Matcher::Set({ negate: false, items: [Word(true)] }))
    'W' => Node::Char(Matcher::Set({ negate: false, items: [Word(false)] }))
    's' => Node::Char(Matcher::Set({ negate: false, items: [Space(true)] }))
    'S' => Node::Char(Matcher::Set({ negate: false, items: [Space(false)] }))
    _ => Node::Char(Matcher::Literal(escape_literal_char(c)))
  }
}

fn parse_class_atom(p : Parser) -> ClassItem raise {
  let c = p.chars[p.pos]
  p.pos += 1
  if c == '\\' {
    if p.pos >= p.chars.length() {
      raise RegexError::Invalid("trailing backslash in character class")
    }
    let e = p.chars[p.pos]
    p.pos += 1
    match e {
      'd' => ClassItem::Digit(true)
      'D' => ClassItem::Digit(false)
      'w' => ClassItem::Word(true)
      'W' => ClassItem::Word(false)
      's' => ClassItem::Space(true)
      'S' => ClassItem::Space(false)
      _ => ClassItem::Literal(escape_literal_char(e))
    }
  } else {
    ClassItem::Literal(c)
  }
}

fn parse_class(p : Parser) -> Node raise {
  p.pos += 1
  let mut negate = false
  if p.pos < p.chars.length() && p.chars[p.pos] == '^' {
    negate = true
    p.pos += 1
  }
  let items : Array[ClassItem] = []
  let mut closed = false
  while p.pos < p.chars.length() {
    if p.chars[p.pos] == ']' {
      p.pos += 1
      closed = true
      break
    }
    let first = parse_class_atom(p)
    let mut is_range = false
    match first {
      Literal(c1) =>
        if p.pos + 1 < p.chars.length() &&
          p.chars[p.pos] == '-' &&
          p.chars[p.pos + 1] != ']' {
          p.pos += 1
          let second = parse_class_atom(p)
          match second {
            Literal(c2) => {
              if c1 > c2 {
                raise RegexError::Invalid(
                  "range out of order in character class",
                )
              }
              items.push(Range(c1, c2))
              is_range = true
            }
            _ =>
              raise RegexError::Invalid(
                "invalid character class range",
              )
          }
        }
      _ => ()
    }
    if !is_range {
      items.push(first)
    }
  }
  if !closed {
    raise RegexError::Invalid("unterminated character class")
  }
  Node::Char(Matcher::Set({ negate, items }))
}

fn parse_group(p : Parser) -> Node raise {
  p.pos += 1
  if p.pos < p.chars.length() && p.chars[p.pos] == '?' {
    p.pos += 1
    if p.pos < p.chars.length() && p.chars[p.pos] == ':' {
      p.pos += 1
    } else {
      raise RegexError::Invalid("unsupported group")
    }
  }
  let inner = parse_alt(p)
  if p.pos >= p.chars.length() || p.chars[p.pos] != ')' {
    raise RegexError::Invalid("unterminated group")
  }
  p.pos += 1
  inner
}

fn parse_atom(p : Parser) -> Node raise {
  let c = p.chars[p.pos]
  match c {
    '(' => parse_group(p)
    '[' => parse_class(p)
    '.' => {
      p.pos += 1
      Node::Char(Matcher::Any)
    }
    '^' => {
      p.pos += 1
      Node::StartAnchor
    }
    '$' => {
      p.pos += 1
      Node::EndAnchor
    }
    '\\' => parse_escape_atom(p)
    '*' | '+' | '?' =>
      raise RegexError::Invalid("nothing to repeat")
    _ => {
      p.pos += 1
      Node::Char(Matcher::Literal(c))
    }
  }
}

fn parse_repeat(p : Parser) -> Node raise {
  let atom = parse_atom(p)
  match try_parse_quantifier(p) {
    Some(q) => {
      let (min, max, greedy) = q
      Node::Repeat(atom, min, max, greedy)
    }
    None => atom
  }
}

fn parse_concat(p : Parser) -> Node raise {
  let nodes : Array[Node] = []
  while p.pos < p.chars.length() {
    let c = p.chars[p.pos]
    if c == '|' || c == ')' {
      break
    }
    nodes.push(parse_repeat(p))
  }
  if nodes.is_empty() {
    Node::Empty
  } else if nodes.length() == 1 {
    nodes[0]
  } else {
    Node::Concat(nodes)
  }
}

fn parse_alt(p : Parser) -> Node raise {
  let branches : Array[Node] = []
  branches.push(parse_concat(p))
  while p.pos < p.chars.length() && p.chars[p.pos] == '|' {
    p.pos += 1
    branches.push(parse_concat(p))
  }
  if branches.length() == 1 {
    branches[0]
  } else {
    Node::Alt(branches)
  }
}

fn parse_pattern(pattern : String) -> Node raise {
  let p : Parser = { chars: pattern.to_array(), pos: 0 }
  let root = parse_alt(p)
  if p.pos < p.chars.length() {
    raise RegexError::Invalid("unmatched ')'")
  }
  root
}

fn Compiler::new() -> Compiler {
  { insts: [] }
}

fn Compiler::push(self : Compiler, inst : Inst) -> Int raise {
  if self.insts.length() >= 20000 {
    raise RegexError::Invalid("regex is too large")
  }
  self.insts.push(inst)
  self.insts.length() - 1
}

fn Compiler::hole(self : Compiler) -> Int raise {
  self.push({ op: Jump, out1: -1, out2: -1 })
}

fn Compiler::patch(self : Compiler, hole : Int, target : Int) -> Unit {
  let inst = self.insts[hole]
  self.insts[hole] = { op: Jump, out1: target, out2: inst.out2 }
}

fn compile_empty(c : Compiler) -> Frag raise {
  let h = c.hole()
  { start: h, hole: h }
}

fn compile_optional(c : Compiler, inner : Node, greedy : Bool) -> Frag raise {
  let cf = compile_node(c, inner)
  let exit = c.hole()
  let start = c.push({
    op: Split,
    out1: if greedy { cf.start } else { exit },
    out2: if greedy { exit } else { cf.start },
  })
  c.patch(cf.hole, exit)
  { start, hole: exit }
}

fn compile_star(c : Compiler, inner : Node, greedy : Bool) -> Frag raise {
  let cf = compile_node(c, inner)
  let exit = c.hole()
  let split = c.push({
    op: Split,
    out1: if greedy { cf.start } else { exit },
    out2: if greedy { exit } else { cf.start },
  })
  c.patch(cf.hole, split)
  { start: split, hole: exit }
}

fn compile_node(c : Compiler, node : Node) -> Frag raise {
  match node {
    Empty => compile_empty(c)
    Char(m) => {
      let h = c.hole()
      let idx = c.push({ op: Char(m), out1: h, out2: -1 })
      { start: idx, hole: h }
    }
    StartAnchor => {
      let h = c.hole()
      let idx = c.push({ op: StartAnchor, out1: h, out2: -1 })
      { start: idx, hole: h }
    }
    EndAnchor => {
      let h = c.hole()
      let idx = c.push({ op: EndAnchor, out1: h, out2: -1 })
      { start: idx, hole: h }
    }
    Concat(nodes) => {
      if nodes.is_empty() {
        compile_empty(c)
      } else {
        let mut frag = compile_node(c, nodes[0])
        for i in 1..<nodes.length() {
          let next = compile_node(c, nodes[i])
          c.patch(frag.hole, next.start)
          frag = { start: frag.start, hole: next.hole }
        }
        frag
      }
    }
    Alt(nodes) => {
      if nodes.is_empty() {
        compile_empty(c)
      } else if nodes.length() == 1 {
        compile_node(c, nodes[0])
      } else {
        let out = c.hole()
        let frags : Array[Frag] = []
        for branch in nodes {
          frags.push(compile_node(c, branch))
        }
        let last = frags.length() - 1
        c.patch(frags[last].hole, out)
        let mut acc_start = frags[last].start
        let mut i = last - 1
        while i >= 0 {
          c.patch(frags[i].hole, out)
          let split = c.push({
            op: Split,
            out1: frags[i].start,
            out2: acc_start,
          })
          acc_start = split
          i -= 1
        }
        { start: acc_start, hole: out }
      }
    }
    Repeat(inner, min, max, greedy) => {
      if min < 0 || min > 1000 {
        raise RegexError::Invalid("invalid repetition count")
      }
      match max {
        Some(mx) =>
          if mx < min || mx > 1000 {
            raise RegexError::Invalid("invalid repetition count")
          }
        None => ()
      }
      if min == 0 && max is Some(0) {
        return compile_empty(c)
      }
      let mut has_result = false
      let mut result_start = 0
      let mut result_hole = 0
      for _ in 0..<min {
        let f = compile_node(c, inner)
        if !has_result {
          result_start = f.start
          result_hole = f.hole
          has_result = true
        } else {
          c.patch(result_hole, f.start)
          result_hole = f.hole
        }
      }
      match max {
        Some(limit) => {
          for _ in min..<limit {
            let f = compile_optional(c, inner, greedy)
            if !has_result {
              result_start = f.start
              result_hole = f.hole
              has_result = true
            } else {
              c.patch(result_hole, f.start)
              result_hole = f.hole
            }
          }
        }
        None => {
          let f = compile_star(c, inner, greedy)
          if !has_result {
            result_start = f.start
            result_hole = f.hole
            has_result = true
          } else {
            c.patch(result_hole, f.start)
            result_hole = f.hole
          }
        }
      }
      if has_result {
        { start: result_start, hole: result_hole }
      } else {
        compile_empty(c)
      }
    }
  }
}

fn build(pattern : String, flags : String) -> Regex raise {
  let mut ignore_case = false
  let mut dot_all = false
  for c in flags {
    match c {
      'i' => ignore_case = true
      's' => dot_all = true
      'g' | 'y' | 'u' => ()
      _ => raise RegexError::Invalid("unsupported flag: \{c}")
    }
  }
  let root = parse_pattern(pattern)
  let c = Compiler::new()
  let frag = compile_node(c, root)
  let match_pc = c.push({ op: Match, out1: -1, out2: -1 })
  c.patch(frag.hole, match_pc)
  {
    insts: c.insts,
    start_pc: frag.start,
    ignore_case,
    dot_all,
  }
}

pub fn compile(pattern : String, flags? : String = "") -> Result[Regex, String] {
  try {
    Ok(build(pattern, flags))
  } catch {
    RegexError::Invalid(msg) => Err(msg)
    _ => Err("invalid regex")
  }
}

fn add_thread(
  prog : Array[Inst],
  visited : Array[Int],
  gen : Int,
  pc : Int,
  start_pos : Int,
  pos : Int,
  len : Int,
  out : Array[(Int, Int)],
) -> Unit {
  if pc < 0 || visited[pc] == gen {
    return
  }
  visited[pc] = gen
  let inst = prog[pc]
  match inst.op {
    Jump => add_thread(prog, visited, gen, inst.out1, start_pos, pos, len, out)
    Split => {
      add_thread(prog, visited, gen, inst.out1, start_pos, pos, len, out)
      add_thread(prog, visited, gen, inst.out2, start_pos, pos, len, out)
    }
    StartAnchor =>
      if pos == 0 {
        add_thread(prog, visited, gen, inst.out1, start_pos, pos, len, out)
      }
    EndAnchor =>
      if pos == len {
        add_thread(prog, visited, gen, inst.out1, start_pos, pos, len, out)
      }
    Char(_) | Match => out.push((pc, start_pos))
  }
}

fn find_match(
  prog : Array[Inst],
  start_pc : Int,
  chars : Array[Char],
  from : Int,
  ignore_case : Bool,
  dot_all : Bool,
) -> (Int, Int)? {
  let len = chars.length()
  if from > len {
    return None
  }
  let visited : Array[Int] = Array::make(prog.length(), 0)
  let mut gen = 0
  let mut raw : Array[(Int, Int)] = []
  let mut best : (Int, Int)? = None
  let mut pos = from
  while pos <= len {
    if best is None {
      raw.push((start_pc, pos))
    }
    if raw.length() > 0 {
      gen += 1
      let current : Array[(Int, Int)] = []
      for t in raw {
        add_thread(prog, visited, gen, t.0, t.1, pos, len, current)
      }
      let next : Array[(Int, Int)] = []
      for t in current {
        let pc = t.0
        let st = t.1
        match prog[pc].op {
          Match => {
            best = Some((st, pos))
            break
          }
          Char(m) =>
            if pos < len && matcher_matches(m, chars[pos], ignore_case, dot_all) {
              next.push((prog[pc].out1, st))
            }
          _ => ()
        }
      }
      raw = next
    }
    if pos == len {
      break
    }
    if raw.length() == 0 && best is Some(_) {
      break
    }
    pos += 1
  }
  best
}

pub fn Regex::is_match(self : Regex, text : String) -> Bool {
  let chars = text.to_array()
  match find_match(
    self.insts,
    self.start_pc,
    chars,
    0,
    self.ignore_case,
    self.dot_all,
  ) {
    Some(_) => true
    None => false
  }
}

pub fn Regex::replace_all(
  self : Regex,
  text : String,
  replacement : String,
) -> String {
  let chars = text.to_array()
  let len = chars.length()
  let sb = StringBuilder()
  let mut last_end = 0
  let mut search_from = 0
  while search_from <= len {
    match find_match(
      self.insts,
      self.start_pc,
      chars,
      search_from,
      self.ignore_case,
      self.dot_all,
    ) {
      None => break
      Some((s, e)) => {
        for i in last_end..<s {
          sb.write_char(chars[i])
        }
        sb.write_string(replacement)
        last_end = e
        if e == s {
          if s < len {
            search_from = s + 1
          } else {
            search_from = len + 1
          }
        } else {
          search_from = e
        }
      }
    }
  }
  for i in last_end..<len {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

fn try_consume_regex_token(chars : Array[Char], start : Int) -> Int {
  let n = chars.length()
  let mut j = start + 1
  while j < n {
    let c = chars[j]
    if c == '\\' {
      j += 2
      continue
    }
    if c == '/' {
      let mut k = j + 1
      while k < n && is_ascii_lower_char(chars[k]) {
        k += 1
      }
      let mut w = k
      while w < n && is_space_char(chars[w]) {
        w += 1
      }
      if w == n || chars[w] == ',' {
        return w
      }
    }
    j += 1
  }
  -1
}

pub fn split_blocked_words(raw : String) -> Array[String] {
  let src = raw.to_array()
  let norm : Array[Char] = Array(capacity=src.length())
  for c in src {
    if c == '，' {
      norm.push(',')
    } else {
      norm.push(c)
    }
  }
  let n = norm.length()
  let segments : Array[String] = []
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let c = norm[i]
    if c == '/' {
      let end = try_consume_regex_token(norm, i)
      if end > i {
        for k in i..<end {
          buf.write_char(norm[k])
        }
        i = end
        continue
      }
      buf.write_char(c)
      i += 1
    } else if c == ',' {
      segments.push(buf.to_string())
      buf.reset()
      i += 1
    } else {
      buf.write_char(c)
      i += 1
    }
  }
  segments.push(buf.to_string())
  let out : Array[String] = []
  for seg in segments {
    let trimmed = seg.trim().to_owned()
    if trimmed.length() > 0 {
      out.push(trimmed)
    }
  }
  out
}

pub fn parse_blocked_word(segment : String) -> ParsedRule {
  let chars = segment.to_array()
  let n = chars.length()
  if n >= 3 && chars[0] == '/' {
    let mut j = n - 1
    while j >= 2 {
      if chars[j] == '/' {
        let mut flags_ok = true
        for k in (j + 1)..<n {
          if !is_ascii_lower_char(chars[k]) {
            flags_ok = false
            break
          }
        }
        if flags_ok {
          let pattern = slice_string(chars, 1, j)
          let flags_sb = StringBuilder()
          for k in (j + 1)..<n {
            let c = chars[k]
            if c != 'g' && c != 'y' {
              flags_sb.write_char(c)
            }
          }
          return {
            pattern,
            is_regex: true,
            flags: flags_sb.to_string(),
          }
        }
      }
      j -= 1
    }
  }
  { pattern: segment, is_regex: false, flags: "" }
}

pub fn compile_rule(
  pattern : String,
  is_regex : Bool,
  flags? : String = "",
) -> CompiledRule {
  let literal_lower = ascii_lower_string(pattern)
  if is_regex {
    match compile(pattern, flags=flags) {
      Ok(re) =>
        {
          raw: pattern,
          pattern,
          is_regex: true,
          regex: Some(re),
          literal_lower,
          invalid_regex: false,
        }
      Err(_) =>
        {
          raw: pattern,
          pattern,
          is_regex: true,
          regex: None,
          literal_lower,
          invalid_regex: true,
        }
    }
  } else {
    {
      raw: pattern,
      pattern,
      is_regex: false,
      regex: None,
      literal_lower,
      invalid_regex: false,
    }
  }
}

pub fn CompiledRule::matches(self : CompiledRule, text : String) -> Bool {
  if self.is_regex && !self.invalid_regex {
    match self.regex {
      Some(re) => re.is_match(text)
      None => false
    }
  } else {
    ascii_lower_string(text).contains(self.literal_lower)
  }
}
