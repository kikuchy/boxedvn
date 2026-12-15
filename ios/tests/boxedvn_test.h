/*
 *  BoxedVN - iOS/iPadOS port of Boxedwine
 *  Copyright (C) 2026  The BoxedWine Team
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.  See license.txt.
 */

#ifndef BOXEDVN_TEST_H
#define BOXEDVN_TEST_H

#include <functional>
#include <sstream>
#include <string>
#include <vector>

namespace boxedvn_test {

struct TestCase {
    const char* name;
    std::function<void()> body;
};

std::vector<TestCase>& registry();
void reportFailure(const char* file, int line, const std::string& message);

extern int failureCount;
extern const char* currentTest;

struct Registrar {
    Registrar(const char* name, std::function<void()> body) {
        registry().push_back(TestCase{name, std::move(body)});
    }
};

template <typename T>
std::string describe(const T& value) {
    std::ostringstream stream;
    stream << value;
    return stream.str();
}

inline std::string describe(bool value) { return value ? "true" : "false"; }

// Compare and report in the same full-expression as the operands. Binding
// a local reference to *getOptional() or getOptional()->value does not
// extend the lifetime of the temporary optional through a later statement.
template <typename Actual, typename Expected>
void checkEqual(const Actual& actual, const Expected& expected,
                const char* file, int line, const char* expression) {
    if (!(actual == expected)) {
        reportFailure(file, line,
                      std::string(expression) + "\n      actual:   " +
                          describe(actual) + "\n      expected: " +
                          describe(expected));
    }
}

}  // namespace boxedvn_test

#define BOXEDVN_TEST(name)                                                  \
    static void name();                                                     \
    static ::boxedvn_test::Registrar registrar_##name(#name, name);         \
    static void name()

#define CHECK(condition)                                                    \
    do {                                                                    \
        if (!(condition)) {                                                 \
            ::boxedvn_test::reportFailure(__FILE__, __LINE__,               \
                                          "CHECK(" #condition ") failed");  \
        }                                                                   \
    } while (false)

#define CHECK_EQ(actual, expected)                                           \
    ::boxedvn_test::checkEqual((actual), (expected), __FILE__, __LINE__,     \
                               "CHECK_EQ(" #actual ", " #expected ")")

// Asserts that `haystack` contains `needle`, so diagnostics can be tested for
// the information they must carry without pinning their exact wording.
#define CHECK_CONTAINS(haystack, needle)                                    \
    do {                                                                    \
        const std::string boxedvn_haystack = (haystack);                    \
        const std::string boxedvn_needle = (needle);                        \
        if (boxedvn_haystack.find(boxedvn_needle) == std::string::npos) {   \
            ::boxedvn_test::reportFailure(                                  \
                __FILE__, __LINE__,                                         \
                std::string("CHECK_CONTAINS failed\n      haystack: ") +    \
                    boxedvn_haystack + "\n      needle:   " +               \
                    boxedvn_needle);                                        \
        }                                                                   \
    } while (false)

#endif  // BOXEDVN_TEST_H
