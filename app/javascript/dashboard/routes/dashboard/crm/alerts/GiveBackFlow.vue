<script setup>
import { ref, useTemplateRef } from 'vue';
import GiveBackDirectDialog from './GiveBackDirectDialog.vue';
import GiveBackGuidanceDialog from './GiveBackGuidanceDialog.vue';
import TakeOverDialog from './TakeOverDialog.vue';

// "Devolver para a IA" and "Assumir", the same in the strip of the conversation,
// in the "IA em silêncio" icon and in Atendimento. Giving back comes first:
// - giveBack: with a doubt of the AI the person writes the guidance; without one
//   it goes back at once (GiveBackDirectDialog warns when the customer waits);
// - guide: always with a text;
// - askToTake: "Assumir", after the person confirms it over giving it back
//   (options of TakeOverDialog); "take" comes with the target.
// targets: { kind, id, conversationId, question, summary }.
const emit = defineEmits(['done', 'failed', 'take', 'busy']);

const guidanceDialog = useTemplateRef('guidanceDialog');
const directDialog = useTemplateRef('directDialog');
const takeOverDialog = useTemplateRef('takeOverDialog');
const asked = ref(null);

const guide = target => guidanceDialog.value.open(target);

const giveBack = async (target, { needsGuidance = true } = {}) => {
  if (needsGuidance) {
    guide(target);
    return;
  }
  emit('busy', true);
  try {
    await directDialog.value.give(target);
  } finally {
    emit('busy', false);
  }
};

const askToTake = (target, { needsGuidance = true, ...options } = {}) => {
  asked.value = { target, needsGuidance };
  takeOverDialog.value.open({ ...target, needsGuidance, ...options });
};

const giveBackAsked = () =>
  giveBack(asked.value.target, { needsGuidance: asked.value.needsGuidance });

defineExpose({ giveBack, guide, askToTake });
</script>

<template>
  <div class="contents">
    <TakeOverDialog
      ref="takeOverDialog"
      @take="emit('take', asked.target)"
      @give-back="giveBackAsked"
    />
    <GiveBackGuidanceDialog
      ref="guidanceDialog"
      @done="target => emit('done', target)"
      @failed="target => emit('failed', target)"
    />
    <GiveBackDirectDialog
      ref="directDialog"
      @done="target => emit('done', target)"
      @failed="target => emit('failed', target)"
      @guide="guide"
    />
  </div>
</template>
