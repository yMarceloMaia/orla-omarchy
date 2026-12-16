# ClickUp no Orla

O widget lista as tarefas abertas atribuídas à conta autenticada no workspace configurado, incluindo subtarefas.

- **Minhas**: tarefas atribuídas a você. **Acompanhando**: tarefas abertas que você criou ou observa, sem estar atribuído, e que mudaram nos últimos 14 dias.
- Os cards são agrupados por **prazo** (atrasadas, hoje, próximos 7 dias…), **prioridade** ou **status**.
- Cada card mostra prioridade, cor do status, tags, caminho espaço/pasta/lista, tarefa pai, progresso do checklist, tempo gasto/estimado, data de início e há quanto tempo foi atualizado.
- Clique em um card para expandir: ele carrega os comentários mais recentes e há quanto tempo a tarefa está no status atual (este último exige a ClickApp *Total time in Status*). O ícone de link abre a tarefa no navegador; **Inbox** abre as notificações.
- O tile da dock mostra em vermelho quantas tarefas estão atrasadas.

1. Gere um token pessoal em **Avatar → Settings → Apps** no ClickUp.
2. No diretório do Orla, execute `python3 plugins/clickup/clickup.py setup` e informe o ID numérico do workspace (o número após `app.clickup.com/`). Cole o token no prompt oculto. O token é salvo com permissões privadas em `~/.config/orla/clickup-token` (ou sob `$XDG_CONFIG_HOME`).
3. No Orla, abra **Settings → Widgets** e ative **ClickUp**.

O widget consulta a API ao ser ativado, ao abrir o painel e ao clicar em **Atualizar tarefas**. Para trocar o workspace ou o token, rode o comando de configuração novamente.
