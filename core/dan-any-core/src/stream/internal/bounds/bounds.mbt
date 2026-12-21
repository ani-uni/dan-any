///|
pub fn pull_end(size : Int, offset : Int, budget : Int) -> Int where {
  proof_require: 0 <= offset && offset < size && size <= 2147483647,
  proof_ensure: pos => offset < pos && pos <= size,
  proof_ensure: pos => budget <= 0 || pos - offset <= budget,
  proof_ensure: pos => pos == size || pos - offset == budget,
} {
  if budget <= 0 || budget >= size - offset { size } else { offset + budget }
}
