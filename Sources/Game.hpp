#pragma once
#include "Contract.hpp"
#include <string>
#include <vector>
namespace waifu {
enum class Action { Hug, Time, Praise, Calm, Place, Pan, Stroke, Withdraw, Pin, Character, Language };
struct Detail { std::string name, unit; double before,after; };
struct Event { State before,after; Param param; std::string message; bool valid; };
Event apply(Game&, Action, float value=0);
std::vector<Detail> detailRows(const Event&);
const char* placeName(int room, int lang=0);
const char* characterName(int character, int lang=0);
std::string dialogue(const State&, Action);
}
