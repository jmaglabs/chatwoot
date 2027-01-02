<script setup>
// Asked after every login: which system to open. A reload or a direct link
// never comes here, and someone with a single system goes straight to it
// (validateActiveAccountRoutes). Someone with none reads that here.
import { computed } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useCurrentSystem } from 'dashboard/composables/useSystems';
import { frontendURL } from 'dashboard/helper/URLHelper';
import { SYSTEM_CHOOSER_PATH } from 'dashboard/helper/systems';
import Auth from 'dashboard/api/auth';
import Icon from 'next/icon/Icon.vue';
import Logo from 'next/icon/Logo.vue';

const { t } = useI18n();
const { options } = useCurrentSystem();
const account = useMapGetter('getCurrentAccount');
const accounts = useMapGetter('getUserAccounts');

// Someone in more than one account reads which one they are entering.
const accountName = computed(() =>
  accounts.value?.length > 1 ? account.value?.name : ''
);

const cards = computed(() =>
  options.value.map(option => ({
    ...option,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    title: t(`ACCOUNT_SYSTEMS.NAMES.${option.key}`),
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    description: t(`ACCOUNT_SYSTEMS.DESCRIPTIONS.${option.key}`),
  }))
);

// Nothing open in this account (the only system of the person is not in the
// installation any more): their other accounts may still have one. A login
// always opens the same account, so the way to them is here.
const isEmpty = computed(() => !cards.value.length);
const otherAccounts = computed(() =>
  isEmpty.value
    ? (accounts.value || [])
        .filter(({ id }) => id !== account.value?.id)
        .map(({ id, name }) => ({
          id,
          name,
          href: frontendURL(`accounts/${id}/${SYSTEM_CHOOSER_PATH}`),
        }))
    : []
);

const logout = () => Auth.logout();
</script>

<template>
  <main
    class="flex w-full h-full px-4 py-8 overflow-y-auto bg-n-slate-2 text-n-slate-12"
    data-system-chooser
  >
    <div class="flex flex-col w-full max-w-xl gap-6 m-auto">
      <header class="flex flex-col items-center gap-2 text-center">
        <Logo class="mb-2 size-10" />
        <p
          v-if="accountName"
          class="m-0 text-sm break-words text-n-slate-11"
          data-system-account
        >
          {{ accountName }}
        </p>
        <h1 class="m-0 text-xl font-medium break-words text-n-slate-12">
          {{
            isEmpty
              ? t('ACCOUNT_SYSTEMS.CHOOSER.EMPTY_TITLE')
              : t('ACCOUNT_SYSTEMS.CHOOSER.TITLE')
          }}
        </h1>
        <p
          class="m-0 text-sm break-words text-n-slate-11"
          :data-system-empty="isEmpty ? '' : undefined"
        >
          {{
            isEmpty
              ? t('ACCOUNT_SYSTEMS.CHOOSER.EMPTY')
              : t('ACCOUNT_SYSTEMS.CHOOSER.SUBTITLE')
          }}
        </p>
      </header>
      <section
        v-if="otherAccounts.length"
        class="flex flex-col gap-2"
        data-system-other-accounts
      >
        <h2 class="m-0 text-sm font-medium text-center text-n-slate-11">
          {{ t('ACCOUNT_SYSTEMS.CHOOSER.OTHER_ACCOUNTS') }}
        </h2>
        <!-- Another account is another session of the page: a full load. -->
        <a
          v-for="item in otherAccounts"
          :key="item.id"
          :href="item.href"
          class="flex items-center justify-between gap-3 min-w-0 p-4 text-sm font-medium rounded-xl outline outline-1 -outline-offset-1 outline-n-container bg-n-card text-n-slate-12 hover:bg-n-alpha-1 focus-visible:outline-n-brand"
        >
          <span class="min-w-0 break-words">{{ item.name }}</span>
          <Icon
            icon="i-lucide-chevron-right"
            class="flex-shrink-0 size-4 text-n-slate-11 rtl:rotate-180"
          />
        </a>
      </section>
      <!-- Two by two; a card left alone on its row takes the whole of it. -->
      <ul v-if="!isEmpty" class="grid gap-3 p-0 m-0 list-none sm:grid-cols-2">
        <li
          v-for="card in cards"
          :key="card.name"
          class="flex min-w-0 sm:last:odd:col-span-2"
        >
          <RouterLink
            :to="card.to"
            class="flex flex-1 gap-3 min-w-0 p-4 text-start rounded-xl outline outline-1 -outline-offset-1 outline-n-container bg-n-card hover:bg-n-alpha-1 focus-visible:outline-n-brand"
            :data-system="card.name"
          >
            <span
              class="flex items-center justify-center flex-shrink-0 rounded-lg size-10 bg-n-blue-4 text-n-blue-11"
            >
              <Icon :icon="card.icon" class="size-5" />
            </span>
            <span class="flex flex-col gap-1 min-w-0">
              <span class="text-base font-medium break-words text-n-slate-12">
                {{ card.title }}
              </span>
              <span class="text-sm text-n-slate-11">
                {{ card.description }}
              </span>
            </span>
          </RouterLink>
        </li>
      </ul>
      <button
        type="button"
        class="self-center px-3 py-2 text-sm rounded-lg text-n-slate-11 hover:text-n-slate-12 hover:bg-n-alpha-2"
        data-system-logout
        @click="logout"
      >
        {{ t('ACCOUNT_SYSTEMS.CHOOSER.LOGOUT') }}
      </button>
    </div>
  </main>
</template>
