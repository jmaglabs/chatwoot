<script setup>
import { useLeadsView } from 'dashboard/composables/useLeadsView';
import ContactsIndex from './ContactsIndex.vue';
import LeadsBoard from './LeadsBoard.vue';

// "Leads": the contacts marked as leads, in the same list as Contacts or as a board.
const { isBoard } = useLeadsView();
</script>

<template>
  <LeadsBoard v-if="isBoard" />
  <ContactsIndex v-else leads-view />
</template>
