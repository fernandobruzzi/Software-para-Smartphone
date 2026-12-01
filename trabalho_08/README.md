# Trabalho 08, Lista de Chats e Listas de Tarefas

Aplicativo Flutter que expande o Trabalho 07 (login, menu lateral e chat com o ChatGPT que monta listas de tarefas) com várias listas e vários chats. Uma tela lista os chats, que podem ser criados com título, abertos, retomados, renomeados e apagados. Outra tela lista as listas de tarefas, que podem ser criadas, abertas, renomeadas e apagadas, e cada lista abre a tela de tarefas dos trabalhos anteriores, com as animações. Pelo chat, a lista sugerida pelo ChatGPT pode virar uma lista nova, substituir uma lista existente ou ser acrescentada a ela. As listas ficam no endpoint `/tarefasv2`, e os títulos no campo `atributos`. Feito para rodar no DartPad (só o `main.dart`).

Rodar de dentro desta pasta com `flutter run -d chrome --dart-define-from-file=dados.json` (precisa do `dados.json` com a chave `API`).

---

# Assignment 08, Chat List and To-Do Lists

Flutter app that extends Assignment 07 (login, side menu and a ChatGPT chat that builds to-do lists) with multiple lists and multiple chats. One screen lists the chats, which can be created with a title, opened, resumed, renamed and deleted. Another screen lists the to-do lists, which can be created, opened, renamed and deleted, and each list opens the to-do screen from the previous assignments, with its animations. From the chat, the list suggested by ChatGPT can become a new list, replace an existing list or be appended to it. Lists are stored on the `/tarefasv2` endpoint, and titles in the `atributos` field. Built to run on DartPad (just `main.dart`).

Run from inside this folder with `flutter run -d chrome --dart-define-from-file=dados.json` (requires `dados.json` with the `API` key).
