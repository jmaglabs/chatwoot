<script setup>
import { reportChannelScope } from 'dashboard/helper/reportChannelScope';
</script>

<template>
  <div class="overflow-auto bg-n-surface-1 w-full px-4 sm:px-6">
    <div class="max-w-5xl mx-auto pb-12">
      <!-- A new channel scope (Canais / E-mail / Todos) reloads the open report -->
      <router-view v-slot="{ Component }">
        <component :is="Component" :key="reportChannelScope" />
      </router-view>
    </div>
  </div>
</template>
