// The same code, written the way the checks ask. `clang-tidy good.cpp -- -std=c++17` passes.
#include <cmath>
#include <string>
#include <utility>
#include <vector>

struct Alarm {
    std::string text;
};

int to_percent(double fraction) {
    return static_cast<int>(std::lround(fraction * 100.0));
}

void queue_alarm(std::vector<Alarm>& queue, Alarm alarm) {
    if (alarm.text.empty()) {
        return;
    }
    queue.push_back(std::move(alarm));
}

Alarm* find_alarm(std::vector<Alarm>& queue) {
    if (queue.empty()) {
        return nullptr;
    }
    return &queue.front();
}
