# ClickUp no Orla

O widget lista as tarefas abertas atribuídas à conta autenticada no workspace configurado, incluindo subtarefas. Clique em um card para abri-lo no navegador ou em **Inbox** para abrir as notificações do ClickUp.

1. Gere um token pessoal em **Avatar → Settings → Apps** no ClickUp.
2. No diretório do Orla, execute `python3 plugins/clickup/clickup.py setup` e informe o ID numérico do workspace (o número após `app.clickup.com/`). Cole o token no prompt oculto. O token é salvo com permissões privadas em `~/.config/orla/clickup-token` (ou sob `$XDG_CONFIG_HOME`).
3. No Orla, abra **Settings → Widgets** e ative **ClickUp**.

O widget consulta a API ao ser ativado, ao abrir o painel e ao clicar em **Atualizar tarefas**. Para trocar o workspace ou o token, rode o comando de configuração novamente.
