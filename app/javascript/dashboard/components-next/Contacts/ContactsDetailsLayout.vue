<script setup>
import { computed, useSlots, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { vOnClickOutside } from '@vueuse/components';
import { useContactBlacklist } from 'dashboard/composables/useContactBlacklist';
import { usePolicy } from 'dashboard/composables/usePolicy';

import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import Breadcrumb from 'dashboard/components-next/breadcrumb/Breadcrumb.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';
import ContactBlacklistNotice from 'dashboard/routes/dashboard/conversation/contact/ContactBlacklistNotice.vue';
import { contactDisplayName } from 'dashboard/helper/contactNames';

const props = defineProps({
  selectedContact: {
    type: Object,
    default: () => ({}),
  },
  isUpdating: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['goToContactsList', 'toggleBlock', 'merge']);

const { t } = useI18n();
const { can } = usePolicy();
const slots = useSlots();
const route = useRoute();

const isContactSidebarOpen = ref(false);

const contactId = computed(() => route.params.contactId);
const { isBlacklisted } = useContactBlacklist(contactId);

const selectedContactName = computed(() => {
  return contactDisplayName(props.selectedContact);
});

const breadcrumbItems = computed(() => {
  const items = [
    {
      label: t('CONTACTS_LAYOUT.HEADER.BREADCRUMB.CONTACTS'),
      link: '#',
    },
  ];
  if (props.selectedContact) {
    items.push({
      label: selectedContactName.value,
    });
  }
  return items;
});

const isContactBlocked = computed(() => {
  return props.selectedContact?.blocked;
});

const handleBreadcrumbClick = () => {
  emit('goToContactsList');
};

const toggleBlock = () => {
  emit('toggleBlock', isContactBlocked.value);
};

// Block and merge are actions, not things to look at: they live in the "⋯" menu.
const showMoreActions = ref(false);
const moreActionsItems = computed(() => [
  {
    label: isContactBlocked.value
      ? t('CONTACTS_LAYOUT.HEADER.UNBLOCK_CONTACT')
      : t('CONTACTS_LAYOUT.HEADER.BLOCK_CONTACT'),
    action: 'toggleBlock',
    value: 'toggleBlock',
    icon: isContactBlocked.value ? 'i-lucide-circle-check' : 'i-lucide-ban',
  },
  {
    label: t('CONTACTS_LAYOUT.HEADER.MERGE_CONTACT'),
    action: 'merge',
    value: 'merge',
    icon: 'i-lucide-merge',
  },
]);
const handleMoreAction = ({ action }) => {
  showMoreActions.value = false;
  if (action === 'toggleBlock') toggleBlock();
  if (action === 'merge') emit('merge');
};

const handleConversationSidebarToggle = () => {
  isContactSidebarOpen.value = !isContactSidebarOpen.value;
};

const closeMobileSidebar = () => {
  if (!isContactSidebarOpen.value) return;
  isContactSidebarOpen.value = false;
};
</script>

<template>
  <section
    class="flex w-full h-full overflow-hidden justify-evenly bg-n-surface-1"
  >
    <div
      class="flex flex-col w-full h-full transition-all duration-300 ltr:2xl:ml-56 rtl:2xl:mr-56"
    >
      <header class="sticky top-0 z-10 px-6 3xl:px-0">
        <div class="w-full mx-auto max-w-[40.625rem]">
          <div
            class="flex flex-col xs:flex-row items-start xs:items-center justify-between w-full py-7 gap-2"
          >
            <Breadcrumb
              :items="breadcrumbItems"
              class="max-w-full"
              @click="handleBreadcrumbClick"
            />
            <div class="flex items-center gap-2">
              <div
                v-if="can('contact_edit')"
                v-on-click-outside="() => (showMoreActions = false)"
                class="relative"
              >
                <Button
                  icon="i-lucide-ellipsis-vertical"
                  size="sm"
                  slate
                  faded
                  :title="$t('CONTACTS_LAYOUT.HEADER.MORE_ACTIONS')"
                  :aria-label="$t('CONTACTS_LAYOUT.HEADER.MORE_ACTIONS')"
                  :aria-expanded="showMoreActions ? 'true' : 'false'"
                  :is-loading="isUpdating"
                  :disabled="isUpdating"
                  data-testid="contact-more-actions"
                  @click="showMoreActions = !showMoreActions"
                />
                <!-- On phones the buttons sit at the start of the line, so the
                     menu opens toward the screen, not past its edge. -->
                <DropdownMenu
                  v-if="showMoreActions"
                  :menu-items="moreActionsItems"
                  class="z-20 w-52 mt-1 top-full ltr:left-0 rtl:right-0 xs:ltr:left-auto xs:ltr:right-0 xs:rtl:right-auto xs:rtl:left-0"
                  @action="handleMoreAction"
                />
              </div>
              <Button
                v-if="isBlacklisted"
                :label="$t('CONTACTS_LAYOUT.HEADER.SEND_MESSAGE')"
                size="sm"
                disabled
              />
              <ComposeConversation v-else :contact-id="contactId">
                <template #trigger>
                  <Button
                    :label="$t('CONTACTS_LAYOUT.HEADER.SEND_MESSAGE')"
                    size="sm"
                  />
                </template>
              </ComposeConversation>
            </div>
          </div>
          <ContactBlacklistNotice
            v-if="isBlacklisted"
            class="mb-3 -mt-3 max-lg:me-10"
            :message="$t('CONTACT_BLACKLIST.CONTACT_PAGE.LOCKED')"
          />
        </div>
      </header>
      <main class="flex-1 px-6 overflow-y-auto 3xl:px-px">
        <div class="w-full py-4 mx-auto max-w-[40.625rem]">
          <slot name="default" />
        </div>
      </main>
    </div>

    <!-- Desktop sidebar -->
    <div
      v-if="slots.sidebar"
      class="hidden lg:flex flex-col min-w-52 w-full max-w-md border-l border-n-weak bg-n-solid-2"
    >
      <div class="shrink-0">
        <slot name="sidebarHeader" />
      </div>
      <div class="flex-1 min-h-0 overflow-y-auto pb-6 pt-3">
        <slot name="sidebar" />
      </div>
    </div>

    <!-- Mobile sidebar container -->
    <div
      v-if="slots.sidebar"
      class="lg:hidden fixed top-0 ltr:right-0 rtl:left-0 h-full z-50 flex justify-end transition-all duration-200 ease-in-out"
      :class="isContactSidebarOpen ? 'w-full' : 'w-16'"
    >
      <!-- Toggle button -->
      <div
        v-on-click-outside="[
          closeMobileSidebar,
          { ignore: ['#contact-sidebar-content'] },
        ]"
        class="flex items-start p-1 w-fit h-fit relative order-1 xs:top-24 top-28 transition-all bg-n-solid-2 border border-n-weak duration-500 ease-in-out"
        :class="[
          isContactSidebarOpen
            ? 'justify-end ltr:rounded-l-full rtl:rounded-r-full ltr:rounded-r-none rtl:rounded-l-none'
            : 'justify-center rounded-full ltr:mr-6 rtl:ml-6',
        ]"
      >
        <Button
          ghost
          slate
          sm
          class="!rounded-full rtl:rotate-180"
          :class="{ 'bg-n-alpha-2': isContactSidebarOpen }"
          :icon="
            isContactSidebarOpen
              ? 'i-lucide-panel-right-close'
              : 'i-lucide-panel-right-open'
          "
          data-contact-sidebar-toggle
          @click="handleConversationSidebarToggle"
        />
      </div>

      <Transition
        enter-active-class="transition-transform duration-200 ease-in-out"
        leave-active-class="transition-transform duration-200 ease-in-out"
        enter-from-class="ltr:translate-x-full rtl:-translate-x-full"
        enter-to-class="ltr:translate-x-0 rtl:-translate-x-0"
        leave-from-class="ltr:translate-x-0 rtl:-translate-x-0"
        leave-to-class="ltr:translate-x-full rtl:-translate-x-full"
      >
        <div
          v-if="isContactSidebarOpen"
          id="contact-sidebar-content"
          class="order-2 w-[85%] sm:w-[50%] flex flex-col bg-n-solid-2 ltr:border-l rtl:border-r border-n-weak shadow-lg"
        >
          <div class="shrink-0">
            <slot name="sidebarHeader" />
          </div>
          <div class="flex-1 min-h-0 overflow-y-auto pb-6 pt-3">
            <slot name="sidebar" />
          </div>
        </div>
      </Transition>
    </div>
  </section>
</template>
