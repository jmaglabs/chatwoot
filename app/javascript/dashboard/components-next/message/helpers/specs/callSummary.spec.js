import { callSummary } from '../callSummary';
import whatsappPt from '../../../../../../../config/locales/whatsapp_voice_calls.pt_BR.yml';
import whatsappEn from '../../../../../../../config/locales/whatsapp_voice_calls.en.yml';
import twilioPt from '../../../../../../../config/locales/twilio_voice_calls.pt_BR.yml';
import twilioEn from '../../../../../../../config/locales/twilio_voice_calls.en.yml';
import videoPt from '../../../../../../../config/locales/conversation_video_calls.pt_BR.yml';
import videoEn from '../../../../../../../config/locales/conversation_video_calls.en.yml';

// Every sentence the server writes in the line of a call. A new or changed one shows up here.
const shortOf = sentences =>
  Object.fromEntries(
    Object.entries(sentences).map(([key, text]) => [key, callSummary(text)])
  );
const phone = ({ twilio_voice_calls: texts }) => {
  const { transferring, returning, returning_declined: declined } = texts;
  return shortOf({ transferring, returning, declined });
};
const video = ({ conversation_video_calls: { activity } }) => {
  const { started, ended, expired } = activity;
  return shortOf({ started, ended, expired });
};

describe('callSummary', () => {
  it('shortens the WhatsApp calls in Portuguese', () => {
    const { log, log_outbound: outbound } =
      whatsappPt.pt_BR.whatsapp_voice_calls;
    expect(shortOf(log)).toEqual({
      ringing: 'Chamando',
      accepting: 'Conectando (%{agent})',
      in_progress: 'Em andamento · atendida por %{agent}',
      completed: 'Recebida · %{duration} · atendida por %{agent}',
      missed: 'Perdida',
      rejected: 'Recusada por %{agent}',
      failed: 'Falhou (%{error})',
    });
    expect(shortOf(outbound)).toEqual({
      dialing: '%{agent} está chamando',
      in_progress: 'Em andamento · feita por %{agent}',
      completed: 'Feita · %{duration} · por %{agent}',
      missed: 'Não atendida · feita por %{agent}',
      rejected: 'Cliente recusou · feita por %{agent}',
      failed: 'Falhou (%{error}) · feita por %{agent}',
    });
  });

  it('shortens the WhatsApp calls in English', () => {
    const { log, log_outbound: outbound } = whatsappEn.en.whatsapp_voice_calls;
    expect(shortOf(log)).toEqual({
      ringing: 'Ringing',
      accepting: 'Connecting (%{agent})',
      in_progress: 'In progress · answered by %{agent}',
      completed: 'Received · %{duration} · answered by %{agent}',
      missed: 'Missed',
      rejected: 'Declined by %{agent}',
      failed: 'Failed (%{error})',
    });
    expect(shortOf(outbound)).toEqual({
      dialing: '%{agent} is calling',
      in_progress: 'In progress · made by %{agent}',
      completed: 'Made · %{duration} · by %{agent}',
      missed: 'Not answered · made by %{agent}',
      rejected: 'Declined by the customer · made by %{agent}',
      failed: 'Failed (%{error}) · made by %{agent}',
    });
  });

  it('shortens the phone calls in Portuguese', () => {
    const { log, log_outbound: outbound } = twilioPt.pt_BR.twilio_voice_calls;
    expect(shortOf(log)).toEqual({
      ringing: 'Recebida de %{number}: chamando',
      accepting: 'Conectando (%{agent})',
      in_progress: 'Em andamento · atendida por %{agent}',
      completed: 'Recebida · %{duration} · atendida por %{agent}',
      missed: 'Perdida de %{number}',
      rejected: 'Recusada',
      failed: 'Falhou (%{error})',
      ai_in_progress: 'Em andamento · atendida pela IA (%{ai})',
      ai_completed: 'Recebida · %{duration} · atendida pela IA (%{ai})',
      ai_message_in_progress:
        'Em andamento · ninguém atendeu, a IA (%{ai}) está anotando um recado',
      ai_message_missed: 'Perdida · recado anotado pela IA (%{ai})',
      menu_choosing: 'Recebida de %{number}: no menu de atendimento',
      menu_message_in_progress: 'Em andamento · o menu está falando a mensagem',
      menu_message_completed: 'Recebida · %{duration} · atendida pelo menu',
      menu_after_hours_in_progress:
        'Recebida de %{number} fora do horário: mensagem de fora do horário',
      menu_after_hours: 'Perdida de %{number} · fora do horário',
    });
    expect(shortOf(outbound)).toEqual({
      dialing: 'Para %{number}: %{agent} está chamando',
      in_progress: 'Em andamento · feita por %{agent}',
      completed: 'Feita · %{duration} · por %{agent}',
      missed: 'Não atendida · feita por %{agent}',
      rejected: 'Ocupado ou recusada · feita por %{agent}',
      failed: 'Falhou (%{error}) · feita por %{agent}',
    });
    expect(phone(twilioPt.pt_BR)).toEqual({
      transferring: 'Em andamento · %{from} está transferindo para %{to}',
      returning:
        'Em andamento · %{from} não atendeu a transferência, voltando para %{to}',
      declined:
        'Em andamento · %{from} recusou a transferência, voltando para %{to}',
    });
  });

  it('shortens the phone calls in English', () => {
    const { log, log_outbound: outbound } = twilioEn.en.twilio_voice_calls;
    expect(shortOf(log)).toEqual({
      ringing: 'Incoming from %{number}: ringing',
      accepting: 'Connecting (%{agent})',
      in_progress: 'In progress · answered by %{agent}',
      completed: 'Incoming · %{duration} · answered by %{agent}',
      missed: 'Missed from %{number}',
      rejected: 'Rejected',
      failed: 'Failed (%{error})',
      ai_in_progress: 'In progress · answered by the AI (%{ai})',
      ai_completed: 'Incoming · %{duration} · answered by the AI (%{ai})',
      ai_message_in_progress:
        'In progress · nobody answered, the AI (%{ai}) is taking a message',
      ai_message_missed: 'Missed · message taken by the AI (%{ai})',
      menu_choosing: 'Incoming from %{number}: in the call menu',
      menu_message_in_progress: 'In progress · the menu is playing a message',
      menu_message_completed: 'Incoming · %{duration} · answered by the menu',
      menu_after_hours_in_progress:
        'Incoming from %{number} after hours: after-hours message',
      menu_after_hours: 'Missed from %{number} · after hours',
    });
    expect(shortOf(outbound)).toEqual({
      dialing: 'To %{number}: %{agent} is calling',
      in_progress: 'In progress · made by %{agent}',
      completed: 'Outgoing · %{duration} · by %{agent}',
      missed: 'Not answered · made by %{agent}',
      rejected: 'Busy or rejected · made by %{agent}',
      failed: 'Failed (%{error}) · made by %{agent}',
    });
    expect(phone(twilioEn.en)).toEqual({
      transferring: 'In progress · %{from} is transferring it to %{to}',
      returning:
        'In progress · %{from} did not take the transfer, back to %{to}',
      declined: 'In progress · %{from} declined the transfer, back to %{to}',
    });
  });

  it('shortens the video calls and still says they are video', () => {
    expect(video(videoPt.pt_BR)).toEqual({
      started: 'Vídeo · iniciada por %{agent}',
      ended: 'Vídeo · encerrada por %{agent} · %{detail}',
      expired: 'Vídeo · encerrada automaticamente · %{detail}',
    });
    expect(video(videoEn.en)).toEqual({
      started: 'Video · started by %{agent}',
      ended: 'Video · ended by %{agent} · %{detail}',
      expired: 'Video · closed automatically · %{detail}',
    });
  });

  it('never touches a name, nor a sentence it does not know', () => {
    expect(callSummary('Ligação feita · 0:18 · por Ligação Direta')).toBe(
      'Feita · 0:18 · por Ligação Direta'
    );
    expect(callSummary('Llamada perdida')).toBe('Llamada perdida');
    expect(callSummary(undefined)).toBe('');
  });
});
