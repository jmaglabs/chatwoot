import { createApp } from 'vue';
import { createI18n } from 'vue-i18n';
import App from '../videoCall/App.vue';
import en from '../videoCall/i18n/en.json';
import ptBR from '../videoCall/i18n/pt_BR.json';

// Public page of a conversation video call (/video-call/:token).
const locale = (navigator.language || 'en').toLowerCase().startsWith('pt')
  ? 'pt_BR'
  : 'en';

const app = createApp(App, { config: window.videoCallConfig || {} });
app.use(
  createI18n({
    legacy: false,
    locale,
    fallbackLocale: 'en',
    messages: { en, pt_BR: ptBR },
  })
);

window.onload = () => {
  app.mount('#app');
};
