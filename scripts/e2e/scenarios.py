"""Vignette's own end-to-end scenarios, in the order `e2e.py run` runs them. Each takes an `App` on a
fresh scratch home and raises `Failed` at the first check that does not hold. The steps they share
are in `steps.py`."""
from drawing import agent_marks_editable, draw_and_done, rename_keeps_drawing, zoom_keys
from instant_draw import capture_origin, instant_draw
from launches import first_launch, launch, relaunch, settings_repair, upgrade
from opening import agent_push, annotate_open, annotate_queue
from sending import (
    send_and_reply, send_and_reply_codex, send_codex_thread_gone, send_grace, send_message, send_target, send_target_codex,
)
from stack import copy_types, corner_card_keeps_slot, corner_select, stack_esc_at_press, stitch

ALL = [launch, first_launch, upgrade, agent_push, annotate_open, send_target, send_target_codex,
       copy_types, stitch,
       instant_draw, relaunch, settings_repair, draw_and_done, annotate_queue, zoom_keys, send_and_reply, send_message, send_grace,
       send_and_reply_codex, send_codex_thread_gone, agent_marks_editable, corner_select, capture_origin,
       rename_keeps_drawing, stack_esc_at_press, corner_card_keeps_slot]
