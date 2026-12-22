// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 clang-retro contributors
//
// C++ checks for errors that the IA-64 code generator had. The general
// C++26 test is examples/cxx26test.cpp. This test adds:
//
// - Many try blocks and returns in one large function: the unwind
//   information of the code after a return block, and the call-site
//   entries of calls that are not in a try block.
// - A class that is not trivial for calls as a function argument
//   (views::reverse of a temporary vector).
// - std::regex and ranges::fold_left: loops that the software pipeliner
//   changes at -O1 and higher.
// - An allocation that fails (operator new[] with a size that overflows).
// - long double (the 80-bit format) in printf and std::format.
//
// It writes "FAIL" and the name of each check that fails, and the count of
// the checks. The exit status is 0 if all checks pass.

#include <algorithm>
#include <cstdio>
#include <format>
#include <functional>
#include <new>
#include <numeric>
#include <ranges>
#include <regex>
#include <stdexcept>
#include <string>
#include <vector>

static int failures, checks;

/// Counts one check and writes its name when it fails.
static void check(bool ok, const char *what) {
  ++checks;
  if (!ok) {
    ++failures;
    std::printf("FAIL %s\n", what);
  }
}

/// The number of Guard objects that were destroyed.
static int dtors;

/// An object that counts its destruction during unwinding.
struct Guard {
  /// Counts the destruction.
  ~Guard() { ++dtors; }
};

/// Throws std::runtime_error after n more frames, each with a Guard.
[[gnu::noinline]] static void deep(int n) {
  Guard g;
  if (n == 0)
    throw std::runtime_error("deep");
  deep(n - 1);
}

/// Returns early when mode is 1, so that the code after the return block
/// must have its own unwind state. Throws when mode is 2.
[[gnu::noinline]] static int early(int mode) {
  std::vector<int> v(4, mode);
  if (mode == 1)
    return v[0];
  deep(mode);
  return v[1];
}

/// The size of an array that cannot be allocated. It is volatile, so that
/// the compiler keeps the allocation.
static volatile std::size_t huge = std::size_t(-1) / 2;
/// The result of the allocation, so that the compiler keeps it.
static int *volatile sink;

int main() {
  try {
    deep(10);
    check(false, "throw");
  } catch (const std::exception &e) {
    check(std::string(e.what()) == "deep" && dtors == 11, "unwind through 11 frames");
  }
  check(early(1) == 1, "early return");
  try {
    early(2);
    check(false, "throw after an early return");
  } catch (const std::runtime_error &) {
    check(true, "throw after an early return");
  }
  // A throw from a call that is not in a try block of this function.
  try {
    try {
      throw 7;
    } catch (...) {
      throw;
    }
  } catch (int v) {
    check(v == 7, "rethrow");
  }
  bool caught = false;
  try {
    sink = new int[huge];
  } catch (const std::bad_alloc &) {
    caught = true;
  }
  check(caught, "bad_array_new_length");

  check(std::ranges::equal(std::views::reverse(std::vector{1, 2, 3}), std::vector{3, 2, 1}),
        "views::reverse of a temporary");
  auto odd_squares = std::views::iota(1, 11) | std::views::filter([](int i) { return i % 2; }) |
                     std::views::transform([](int i) { return i * i; });
  check(std::ranges::fold_left(odd_squares, 0, std::plus{}) == 165, "ranges::fold_left");
  std::regex re("([a-z]+)-([0-9]+)");
  std::smatch sm;
  std::string text = "item-42";
  check(std::regex_match(text, sm, re) && sm[2] == "42", "regex");

  // printf writes all 64 bits of the 80-bit format. libc++ formats long
  // double as double.
  char ld[40];
  std::snprintf(ld, sizeof ld, "%.20Lg", 1.0L / 3);
  check(std::string(ld) == "0.33333333333333333334", "printf long double");
  check(std::format("{}", 1.0L / 3) == std::format("{}", 1.0 / 3), "format long double");

  std::printf("ia64cxx: %d checks, %d failures\n", checks, failures);
  return failures != 0;
}
