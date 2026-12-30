// Floating-point std::from_chars is missing from the Android NDK's libc++ (r27),
// where a double& argument silently binds to the deleted bool overload.
// lego_from_chars forwards floating-point parses to the SDK's C-locale
// fallback there and is plain std::from_chars everywhere else.
#pragma once

#include <charconv>
#include <type_traits>

#if defined(__ANDROID__)
#include <rex/string/numeric.h>
#endif

template <typename T>
inline std::from_chars_result lego_from_chars(const char* first, const char* last, T& value) {
#if defined(__ANDROID__)
  if constexpr (std::is_floating_point_v<T>) {
    return rex::string::detail::portable_float_from_chars(first, last, value);
  } else
#endif
  {
    return std::from_chars(first, last, value);
  }
}
