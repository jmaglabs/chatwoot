<script setup>
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import Button from 'dashboard/components-next/button/Button.vue';

const organize = () => emitter.emit(BUS_EVENTS.ORGANIZE_SIDEBAR);
</script>

<template>
  <div class="flex items-start justify-between w-full gap-2">
    <div class="min-w-0">
      <span class="text-sm font-medium leading-6 text-n-slate-12">
        {{ $t('NAV_HUB.ORGANIZE.PROFILE_TITLE') }}
      </span>
      <p class="text-n-slate-11">{{ $t('NAV_HUB.ORGANIZE.PROFILE_NOTE') }}</p>
    </div>
    <Button
      sm
      faded
      slate
      class="flex-shrink-0"
      icon="i-lucide-sliders-horizontal"
      :label="$t('NAV_HUB.ORGANIZE.OPEN')"
      @click="organize"
    />
  </div>
</template>
