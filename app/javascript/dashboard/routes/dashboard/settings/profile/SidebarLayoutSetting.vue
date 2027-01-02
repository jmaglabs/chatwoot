<script setup>
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useCurrentSystem } from 'dashboard/composables/useSystems';
import Button from 'dashboard/components-next/button/Button.vue';

// Only the menu of the Chat has areas and screens to arrange.
const { isChatSystem } = useCurrentSystem();

const organize = () => emitter.emit(BUS_EVENTS.ORGANIZE_SIDEBAR);
</script>

<template>
  <div
    v-if="isChatSystem"
    class="flex items-start justify-between w-full gap-2"
    data-sidebar-layout-setting
  >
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
