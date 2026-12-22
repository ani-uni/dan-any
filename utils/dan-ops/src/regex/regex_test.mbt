fn ok_regex(pattern : String, flags? : String = "") -> @regex.Regex {
  match @regex.compile(pattern, flags=flags) {
    Ok(re) => re
    Err(msg) => abort("compile failed: \{msg}")
  }
}

///|
test "literals, substrings, case sensitivity and i flag" {
  assert_true(ok_regex("abc").is_match("xxabcyy"))
  assert_true(!ok_regex("abc").is_match("ab"))
  assert_true(!ok_regex("abc").is_match("ABC"))
  assert_true(ok_regex("abc", flags="i").is_match("xxABCyy"))
  assert_true(ok_regex("HeLLo", flags="i").is_match("hello world"))
}

///|
test "dot, s flag and Unicode code points" {
  assert_true(ok_regex(".").is_match("a"))
  assert_true(ok_regex(".").is_match("弹"))
  assert_true(!ok_regex(".").is_match("\n"))
  assert_true(ok_regex(".", flags="s").is_match("\n"))
  assert_true(ok_regex("你好").is_match("说你好呀"))
  assert_true(ok_regex("^.$").is_match("😀"))
}

///|
test "escapes and shorthand classes" {
  assert_true(ok_regex("\\d+").is_match("abc123"))
  assert_true(!ok_regex("^\\d+$").is_match("abc123"))
  assert_true(ok_regex("\\D+").is_match("abc"))
  assert_true(ok_regex("\\w+").is_match("a_1-"))
  assert_true(ok_regex("\\W+").is_match("a-"))
  assert_true(ok_regex("\\s+").is_match("a \tb"))
  assert_true(ok_regex("\\S+").is_match(" abc"))
  assert_true(ok_regex("a\\tb\\nc").is_match("a\tb\nc"))
  assert_true(ok_regex("a\\.b").is_match("a.b"))
  assert_true(!ok_regex("a\\.b").is_match("axb"))
  assert_true(ok_regex("a\\/b").is_match("a/b"))
  assert_true(ok_regex("a\\\\b").is_match("a\\b"))
}

///|
test "character classes, ranges and negation" {
  assert_true(ok_regex("[abc]+").is_match("zzcabz"))
  assert_true(!ok_regex("[abc]+").is_match("zzz"))
  assert_true(ok_regex("[^abc]+").is_match("xyz"))
  assert_true(!ok_regex("^[^abc]+$").is_match("xay"))
  assert_true(ok_regex("[a-z0-9]+").is_match("---abc123---"))
  assert_true(ok_regex("[A-Z]", flags="i").is_match("a"))
  assert_true(ok_regex("[\\d]+").is_match("x42"))
  assert_true(ok_regex("[^\\d]+").is_match("abc"))
  assert_true(ok_regex("[a-]+").is_match("a-a"))
  assert_true(ok_regex("[]").is_match("") == false)
}

///|
test "alternation, groups, non-capturing groups" {
  assert_true(ok_regex("cat|dog").is_match("hotdog"))
  assert_true(!ok_regex("^(cat|dog)$").is_match("hotdog"))
  assert_true(ok_regex("^(?:ab|cd)+$").is_match("abcdab"))
  assert_true(ok_regex("(ab)+").is_match("zzababzz"))
}

///|
test "quantifiers, bounded repeats and lazy forms" {
  assert_true(ok_regex("^ab*c$").is_match("ac"))
  assert_true(ok_regex("^ab+c$").is_match("abbbc"))
  assert_true(!ok_regex("^ab+c$").is_match("ac"))
  assert_true(ok_regex("^ab?c$").is_match("ac"))
  assert_true(ok_regex("^a{3}$").is_match("aaa"))
  assert_true(!ok_regex("^a{3}$").is_match("aa"))
  assert_true(ok_regex("^a{2,}$").is_match("aaaaa"))
  assert_true(ok_regex("^a{2,4}$").is_match("aaa"))
  assert_true(!ok_regex("^a{2,4}$").is_match("aaaaa"))
  assert_eq(ok_regex("a+").replace_all("aaa", "X"), "X")
  assert_eq(ok_regex("a+?").replace_all("aaa", "X"), "XXX")
  assert_eq(ok_regex("<.*>").replace_all("<a><b>", "#"), "#")
  assert_eq(ok_regex("<.*?>").replace_all("<a><b>", "#"), "##")
}

///|
test "anchors" {
  assert_true(ok_regex("^abc$").is_match("abc"))
  assert_true(!ok_regex("^abc$").is_match("xabc"))
  assert_true(!ok_regex("^abc$").is_match("abcx"))
  assert_true(ok_regex("^abc").is_match("abcdef"))
  assert_true(ok_regex("def$").is_match("abcdef"))
  assert_true(!ok_regex("^abc$").is_match("abc\n"))
}

///|
test "invalid patterns return Err" {
  assert_true(@regex.compile("(") is Err(_))
  assert_true(@regex.compile("[abc") is Err(_))
  assert_true(@regex.compile("a{2,1}") is Err(_))
  assert_true(@regex.compile("a**") is Err(_))
  assert_true(@regex.compile("(?=x)") is Err(_))
  assert_true(@regex.compile("abc", flags="q") is Err(_))
}

///|
test "ReDoS pathological pattern finishes instantly" {
  let text = String::make(30, 'a')
  assert_true(!ok_regex("(a+)+b").is_match(text))
  assert_true(ok_regex("^(a+)+$").is_match(text))
}

///|
test "replace_all including zero width matches" {
  assert_eq(ok_regex("\\d+").replace_all("a1b22c333", "#"), "a#b#c#")
  assert_eq(ok_regex("a*").replace_all("ba", "X"), "XbXX")
  assert_eq(ok_regex("^").replace_all("abc", ">"), ">abc")
  assert_eq(ok_regex("$").replace_all("abc", "<"), "abc<")
  assert_eq(ok_regex("x").replace_all("abc", "y"), "abc")
}

///|
test "split_blocked_words preserves regex commas and normalizes commas" {
  assert_eq(
    @regex.split_blocked_words("foo,/a,b/i, /bar/gi ， baz"),
    ["foo", "/a,b/i", "/bar/gi", "baz"],
  )
  assert_eq(@regex.split_blocked_words("a，b"), ["a", "b"])
  assert_eq(@regex.split_blocked_words(" , , "), [])
  assert_eq(@regex.split_blocked_words("/a{1,2}/i,x"), ["/a{1,2}/i", "x"])
  assert_eq(@regex.split_blocked_words("a/b,c"), ["a/b", "c"])
  assert_eq(@regex.split_blocked_words(""), [])
}

///|
test "parse_blocked_word recognizes slashes and strips g/y flags" {
  let r = @regex.parse_blocked_word("/abc/gi")
  assert_eq(r.pattern, "abc")
  assert_true(r.is_regex)
  assert_eq(r.flags, "i")
  let r2 = @regex.parse_blocked_word("/a,b/imsy")
  assert_eq(r2.pattern, "a,b")
  assert_eq(r2.flags, "ims")
  let r3 = @regex.parse_blocked_word("plain")
  assert_eq(r3.pattern, "plain")
  assert_true(!r3.is_regex)
  let r4 = @regex.parse_blocked_word("//")
  assert_true(!r4.is_regex)
}

///|
test "compile_rule: literal, regex and invalid fallback" {
  let literal = @regex.compile_rule("abc", false)
  assert_true(literal.matches("xxABCyy"))
  assert_true(!literal.matches("xx"))
  let re = @regex.compile_rule("^a\\d+$", true)
  assert_true(re.matches("a123"))
  assert_true(!re.matches("x123"))
  let caseless = @regex.compile_rule("FOO", true, flags="i")
  assert_true(caseless.matches("foo"))
  let broken = @regex.compile_rule("(", true)
  assert_true(broken.invalid_regex)
  assert_true(broken.matches("x(y"))
  let bad_range = @regex.compile_rule("[z-a]", true)
  assert_true(bad_range.invalid_regex)
  assert_true(bad_range.matches("has [z-a] inside"))
}
