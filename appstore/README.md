# Publicar a Swapecito na App Store

O que preencher no App Store Connect (appstoreconnect.apple.com → Apps → Swapecito), secção a secção.
Os textos da ficha estão em [listing.md](listing.md) e as capturas de ecrã em [screenshots/](screenshots/).

## 0. Base de dados (uma vez)

- Corre `supabase/migrations/20261019000000_delete_account.sql` no SQL editor do **dev** e depois da **prod**. É o que faz funcionar **Apagar conta** na app, e a Apple testa isso.
- Tem comandos DELETE e DROP CONSTRAINT, por isso não dá pelo conector: cola o ficheiro inteiro e carrega em Run. Pode ser corrido mais do que uma vez sem problema.

## 1. Build

- Envia um build de **prod**: GitHub → Actions → **iOS · TestFlight** → Run workflow → `prod`.
- Testa-o no TestFlight antes de submeter: entrar, ver o calendário, pedir uma troca, o widget, as ligações de privacidade e suporte no Perfil, e **Eliminar conta** (Perfil e definições, em baixo).

## 2. App Information (Informações da app)

| Campo | Valor |
|---|---|
| Nome | Swapecito |
| Idioma principal | Português (Portugal) |
| Categoria principal | Produtividade |
| Categoria secundária | Negócios |
| Bundle ID | com.swapecito.app |
| Classificação de conteúdo | ver o ponto 5 |

Em **Localizations** adiciona English (U.K.) e Español (España), cada um com os textos de `listing.md`.

## 3. Pricing and Availability (Preço e disponibilidade)

- Preço: **Grátis**.
- Países: todos, ou só os que quiseres (por exemplo Portugal, Espanha, Reino Unido).

## 4. App Privacy (Privacidade da app)

- **Privacy Policy URL:** https://fq-organization.github.io/ShiftSwaap/privacy.html
- Carrega em **Get Started** → "Sim, recolhemos dados" e marca:

| Tipo de dados | Usado para | Ligado à identidade | Usado para seguimento |
|---|---|---|---|
| Contact Info → Name | App Functionality | Sim | Não |
| Contact Info → Email Address | App Functionality | Sim | Não |
| Contact Info → Phone Number (opcional no perfil) | App Functionality | Sim | Não |
| User Content → Other User Content (turnos, mensagens, eventos) | App Functionality | Sim | Não |
| Identifiers → User ID | App Functionality | Sim | Não |
| Usage Data → Product Interaction (contagens de ações) | Analytics, App Functionality | Sim | Não |

- Não marques: localização, contactos do telefone, fotos, dados financeiros, dados de saúde, histórico de navegação, diagnóstico, publicidade.
- Estas respostas correspondem à política de privacidade e ao `PrivacyInfo.xcprivacy` da app.

## 5. Age Rating (Classificação etária)

- Responde "Nenhum" a violência, conteúdo sexual, linguagem, drogas, jogo, terror e temas médicos.
- **Conteúdo gerado pelo utilizador / Mensagens e chat: Sim.** Os membros de uma sala falam entre si na conversa da sala.
- **Acesso à web sem restrições: Não.**
- O App Store Connect calcula a idade a partir daqui; com chat entre utilizadores costuma dar 12+ ou 13+.

## 6. Versão 1.0 (a página da versão)

- **Capturas de ecrã:** em iPhone **6,9"**, arrasta as imagens de `screenshots/pt/` (depois `en/` e `es/` nas outras línguas). As do 6,5" são opcionais: a Apple usa as do 6,9".
- **Promotional Text, Description, Keywords:** os de `listing.md`.
- **Support URL:** https://fq-organization.github.io/ShiftSwaap/support.html
- **Marketing URL** (opcional): https://fq-organization.github.io/ShiftSwaap/
- **Copyright:** `2027 Francisco Quinaz`
- **Build:** escolhe o build de prod que testaste.

## 7. App Review Information (Informação para revisão)

A Apple precisa de entrar na app. Na base de dados de **prod**, cria duas contas de teste:
1. `franciscoquinazdev+review@gmail.com` e `franciscoquinazdev+review2@gmail.com`. O Gmail entrega os dois endereços na tua caixa, por isso consegues confirmá-los.
2. Com a primeira conta, cria uma sala "Demo", adiciona turnos para as próximas semanas, convida a segunda conta e dá-lhe alguns turnos também.
3. Deixa um pedido de troca aberto, para o revisor ver uma oferta.

Preenche:
- **Sign-in required:** Sim, com o email e a palavra-passe da primeira conta.
- **Contact:** Francisco Quinaz, franciscoquinazdev@gmail.com, o teu telefone.
- **Notes** (em inglês):

```
Swapecito lets shift-working teams (hospitals, restaurants, fire stations) run their rota and swap shifts.
Rooms are private and invite-only; the demo account is the admin of the room "Demo Team", which already has shifts
and an open swap request with an offer from Ana to accept (Demo Team → Feed).

What to try:
- Calendar: your shifts from every room, with month, week and agenda views.
- Tap a shift → Swap / Sell / Give away. Colleagues who can take it get an offer to accept.
- Room → Settings: rules (rest hours, max shifts, who must be on each shift), people, invites, reports.
- Home Screen widget "My week" (long-press the Home Screen → + → Swapecito) shows this week's shifts.
- Account deletion: Profile & settings → Delete account.

Sign-in is email and password only (no third-party sign-in). No ads, no tracking, no in-app purchases.
Content moderation: room admins can remove members (Settings → People); users can report content to
franciscoquinazdev@gmail.com, linked from the app's support page.
```

## 8. Submeter

- **Version Release:** "Manually release this version", para escolheres quando sai depois da aprovação.
- **Add for Review** → **Submit to App Review**. A revisão costuma levar de 1 a 3 dias.

## Riscos conhecidos na revisão

- **Diretriz 4.2 (funcionalidade mínima):** a app é a web app dentro de um invólucro nativo, e a Apple às vezes recusa apps "que são só um site". A nossa tem o widget nativo e funciona a partir dos ficheiros incluídos na app, não de um site remoto. Se recusarem, a resposta habitual é juntar mais funções nativas, por exemplo notificações push.
- **Diretriz 1.2 (conteúdo gerado pelo utilizador):** a conversa da sala é entre colegas convidados. As notas acima explicam como se remove um membro e como se denuncia conteúdo. Se pedirem mais, o passo seguinte é um botão "Denunciar" em cada mensagem.
