<script setup>
import { LABEL_USES } from 'dashboard/helper/labelUsage';

// Where the label can be picked: on conversations, on contacts or on both.
const model = defineModel({ type: String, default: 'both' });
</script>

<template>
  <div class="w-full mb-4">
    <label for="label-applies-to">
      {{ $t('LABEL_MGMT.FORM.USE.LABEL') }}
      <select
        id="label-applies-to"
        v-model="model"
        class="!mb-1"
        data-testid="label-applies-to"
      >
        <option v-for="use in LABEL_USES" :key="use" :value="use">
          {{ $t(`LABEL_MGMT.USE.OPTION.${use.toUpperCase()}`) }}
        </option>
      </select>
    </label>
    <p class="mb-0 text-label-small text-n-slate-11">
      {{ $t('LABEL_MGMT.FORM.USE.HELP') }}
    </p>
  </div>
</template>
