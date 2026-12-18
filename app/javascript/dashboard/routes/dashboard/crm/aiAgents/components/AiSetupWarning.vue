<script setup>
import { computed, onMounted, ref } from 'vue';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiSetupNotice from './AiSetupNotice.vue';
import { setupProblem } from '../helpers';

// Tells the admin why agents will not answer: no key of any provider, or AI
// paused for the account by support.
const props = defineProps({
  // The agent form says there is no key in the place of its provider field.
  skipNoKey: { type: Boolean, default: false },
});
const emit = defineEmits(['loaded']);

const settings = ref(null);

const problem = computed(() => {
  const found = setupProblem(settings.value);
  return props.skipNoKey && found === 'NO_KEY' ? null : found;
});

onMounted(async () => {
  try {
    const { data } = await CrmAiAPI.getSettings();
    settings.value = data;
    emit('loaded', data);
  } catch (error) {
    settings.value = null;
  }
});
</script>

<template>
  <AiSetupNotice v-if="problem" :problem="problem" />
</template>
