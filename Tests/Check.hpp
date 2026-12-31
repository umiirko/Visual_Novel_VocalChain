#pragma once
#include <cstdio>
#include <cstdlib>
// A failed precondition should end a command-line test without a crash report.
#define CHECK(condition) do { if (!(condition)) { \
    std::fprintf(stderr, "%s:%d 검사 실패 — %s\n", __FILE__, __LINE__, #condition); \
    std::exit(EXIT_FAILURE); \
} } while (false)
