"""Fuzzy local command conversation agent."""
from __future__ import annotations

from difflib import SequenceMatcher
import re

from homeassistant.core import HomeAssistant
from homeassistant.helpers import intent
from homeassistant.components.conversation import get_agent_manager
from homeassistant.components.conversation.models import (
    AbstractConversationAgent, ConversationInput, ConversationResult,
)

DOMAIN = "ha_matcher"

COMMANDS = {
    "tv_on": ("включи телевизор", "shell_command.server_tv_on"),
    "tv_off": ("выключи телевизор", "shell_command.server_tv_off"),
    "sleep": ("крепкий сон", "shell_command.server_manual_sleep"),
    "confirm": ("да", None),
    "cancel": ("нет", None),
    "time": ("который час", None),
}
THRESHOLD = 0.72

def clean(value: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"[^\w\s]", " ", value.lower())).strip()

class MatcherAgent(AbstractConversationAgent):
    supported_languages = ["ru"]

    def __init__(self, hass: HomeAssistant) -> None:
        self.hass = hass

    async def async_process(self, user_input: ConversationInput) -> ConversationResult:
        text = clean(user_input.text)
        ranked = sorted(
            ((name, SequenceMatcher(None, text, clean(phrase)).ratio())
             for name, (phrase, _) in COMMANDS.items()),
            key=lambda item: item[1], reverse=True,
        )
        name, confidence = ranked[0]
        if confidence < THRESHOLD:
            default = get_agent_manager(self.hass).default_agent
            return await default.async_process(user_input)
        service = COMMANDS[name][1]
        if service:
            domain, service_name = service.split(".", 1)
            await self.hass.services.async_call(domain, service_name, blocking=True)
        response = intent.IntentResponse(language=user_input.language)
        response.async_set_speech({"plain": {"speech": f"Готово: {name}", "extra_data": None}})
        return ConversationResult(response=response, conversation_id=user_input.conversation_id)

async def async_setup(hass: HomeAssistant, config: dict) -> bool:
    return True


async def async_setup_entry(hass: HomeAssistant, entry) -> bool:
    get_agent_manager(hass).async_set_agent(entry.entry_id, MatcherAgent(hass))
    return True


async def async_unload_entry(hass: HomeAssistant, entry) -> bool:
    get_agent_manager(hass).async_unset_agent(entry.entry_id)
    return True
