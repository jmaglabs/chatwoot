<script setup>
// Where something goes out: the networks, and the login of the ones that do
// not let us post yet.
import { computed } from 'vue';

import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ConnectionNotice from './ConnectionNotice.vue';
import NetworkName from './NetworkName.vue';

const props = defineProps({
  label: { type: String, required: true },
  connections: { type: Array, required: true },
});
const emit = defineEmits(['reconnected']);
const chosenIds = defineModel({ type: Array, required: true });

const unready = computed(() =>
  props.connections.filter(
    ({ can_publish: canPublish }) => canPublish === false
  )
);
const toggle = id => {
  chosenIds.value = chosenIds.value.includes(id)
    ? chosenIds.value.filter(chosen => chosen !== id)
    : [...chosenIds.value, id];
};
</script>

<template>
  <fieldset class="flex flex-col gap-3 p-0 m-0 border-0">
    <legend class="p-0 mb-2 text-sm font-medium text-n-slate-12">
      {{ label }}
    </legend>
    <label
      v-for="connection in connections"
      :key="connection.id"
      class="flex items-center gap-2 mb-0 text-sm text-n-slate-12"
      data-testid="network"
    >
      <Checkbox
        class="shrink-0"
        :model-value="chosenIds.includes(connection.id)"
        :disabled="
          connection.can_publish === false && !chosenIds.includes(connection.id)
        "
        @change="toggle(connection.id)"
      />
      <NetworkName :network="connection.network" class="shrink-0" />
      <span
        v-if="connection.username"
        class="min-w-0 text-n-slate-11 [overflow-wrap:anywhere]"
      >
        {{ `@${connection.username}` }}
      </span>
    </label>
    <ConnectionNotice
      v-for="connection in unready"
      :key="connection.id"
      :connection="connection"
      @reconnected="emit('reconnected')"
    />
  </fieldset>
</template>
