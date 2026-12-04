#pragma once

// Two C++23 library facilities luciole uses are missing from libc++ (their
// feature macros are commented out in <version>, and Chimera ships no
// libstdc++), so provide the subset the project actually needs:
//
//   * std::move_only_function -- type-erased move-only callable.
//   * std::atomic<std::shared_ptr<T>> -- only store()/load() are used.

#include <cstddef>
#include <functional>
#include <memory>
#include <mutex>
#include <type_traits>
#include <utility>

namespace luciole_compat {

template <class Sig>
class move_only_function;

template <class R, class... Args>
class move_only_function<R(Args...)> {
    template <class F>
    static R thunk(void *obj, Args... args) {
        return std::invoke(*static_cast<F *>(obj), std::forward<Args>(args)...);
    }

    template <class F>
    static void destroy(void *obj) {
        delete static_cast<F *>(obj);
    }

    std::unique_ptr<void, void (*)(void *)> obj_{nullptr, nullptr};
    R (*fn_)(void *, Args...) = nullptr;

  public:
    move_only_function() noexcept = default;
    move_only_function(std::nullptr_t) noexcept {}

    template <class F,
              class D = std::remove_cvref_t<F>,
              class = std::enable_if_t<!std::is_same_v<D, move_only_function>>>
    move_only_function(F &&fn)
        : obj_(new D(std::forward<F>(fn)), &destroy<D>), fn_(&thunk<D>) {}

    move_only_function(move_only_function &&) noexcept = default;
    move_only_function &operator=(move_only_function &&) noexcept = default;
    move_only_function(const move_only_function &) = delete;
    move_only_function &operator=(const move_only_function &) = delete;

    explicit operator bool() const noexcept { return fn_ != nullptr; }

    R operator()(Args... args) {
        return fn_(obj_.get(), std::forward<Args>(args)...);
    }
};

template <class T>
class atomic_shared_ptr {
    mutable std::mutex lock_;
    std::shared_ptr<T> value_;

  public:
    atomic_shared_ptr() = default;
    atomic_shared_ptr(std::nullptr_t) noexcept {}

    void store(std::shared_ptr<T> value) {
        std::lock_guard<std::mutex> guard(lock_);
        value_ = std::move(value);
    }

    std::shared_ptr<T> load() const {
        std::lock_guard<std::mutex> guard(lock_);
        return value_;
    }
};

}  // namespace luciole_compat
