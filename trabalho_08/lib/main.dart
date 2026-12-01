import 'package:flutter/material.dart';

import 'dart:async';

import 'package:http/http.dart' as http;

import 'dart:convert';

import 'dart:math';

const enderecoApi = String.fromEnvironment("API");
// Altura fixa para que o top de qualquer posição seja posição × altura.
const alturaItensLista = 100.0;
const duracaoAnimacoes = Duration(seconds: 1);

// O app começa pelo login; as outras telas só abrem depois de um token válido.
void main() => runApp(const MaterialApp(home: TelaLogin()));

// ---------------------------------------------------------------------------
// Funções compartilhadas: ficam fora das classes para todas as telas enxergarem.
// As que mexem na tela recebem o context de quem chama.
// ---------------------------------------------------------------------------

// Usada por todas as telas quando o token vence (401). O pushReplacement tira a tela atual da pilha, sem deixar seta para voltar.
void voltarAoLogin(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text("Sua sessão expirou. Faça login novamente!")),
  );

  Navigator.pushReplacement(
    context,
    MaterialPageRoute(builder: (context) => const TelaLogin()),
  );
}

// A API manda o motivo do erro no campo message. Se o corpo não for JSON (um 502 com HTML, por exemplo), o jsonDecode falharia, então o try segura e mostra só o código.
void mostrarErroApi(BuildContext context, http.Response response) {
  String mensagem = "Erro ${response.statusCode}";
  try {
    final corpo = jsonDecode(response.body);
    if (corpo is Map && corpo["message"] != null) {
      mensagem = corpo["message"];
    }
  } catch (_) {}
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensagem)));
}

// Todas as chamadas, menos cadastro e login, levam o crachá. O Content-Type não atrapalha no GET e no DELETE, então vai sempre junto.
Map<String, String> cabecalhosApi(String token) => {
  "Content-Type": "application/json",
  "Authorization": "Bearer $token",
};

// O POST de /conversas e de /tarefasv2 só devolve a linha criada (com o id) se receber este cabeçalho; sem ele o corpo vem vazio.
Map<String, String> cabecalhosApiComRetorno(String token) => {
  ...cabecalhosApi(token),
  "Prefer": "return=representation",
};

// POST que cria devolve 201, PATCH e DELETE devolvem 204: qualquer 2xx é sucesso.
bool deuCerto(http.Response response) =>
    response.statusCode >= 200 && response.statusCode < 300;

// O título fica no campo atributos, que é JSON livre: pode não ser um Map ou não ter "titulo". Nesses casos devolve "".
String lerTitulo(dynamic atributos) {
  if (atributos is Map && atributos["titulo"] is String) {
    return (atributos["titulo"] as String).trim();
  }
  return "";
}

// Junta o título novo aos atributos que já existiam, para o PATCH não apagar outras informações (como o conversa_id de uma lista).
Map<String, dynamic> atributosComTitulo(dynamic atributos, String titulo) {
  final Map<String, dynamic> novos = atributos is Map
      ? Map<String, dynamic>.from(atributos)
      : {};
  novos["titulo"] = titulo;
  return novos;
}

String tituloDaLista(dynamic lista) {
  final titulo = lerTitulo(lista["atributos"]);
  return titulo.isNotEmpty ? titulo : "Lista sem título";
}

// A API manda as datas no formato ISO (2026-11-26T10:00:00-03:00); aqui vira 26/11/2026 10:00 no fuso do aparelho.
String formatarData(dynamic textoData) {
  final data = DateTime.tryParse("$textoData");
  if (data == null) return "";
  final local = data.toLocal();
  String doisDigitos(int n) => n.toString().padLeft(2, "0");
  return "${doisDigitos(local.day)}/${doisDigitos(local.month)}/${local.year} "
      "${doisDigitos(local.hour)}:${doisDigitos(local.minute)}";
}

// Acrescenta as tarefas novas a uma lista no formato salvo ({texto, concluded}). Vazias e repetidas não entram, porque o texto é a chave única da tarefa (a mesma regra do incluirTarefa).
List<dynamic> juntarTarefas(List<dynamic> atuais, List<String> novas) {
  // Copiada, para não mexer na lista que veio do jsonDecode.
  final List<dynamic> resultado = List<dynamic>.from(atuais);
  for (final texto in novas) {
    final textoLimpo = texto.trim();
    if (textoLimpo.isNotEmpty &&
        !resultado.any((t) => t is Map && t["texto"] == textoLimpo)) {
      // As novas entram no fim das pendentes, antes das concluídas, como na tela.
      final posicao = resultado
          .where((t) => t is Map && t["concluded"] != true)
          .length;
      resultado.insert(posicao, {"texto": textoLimpo, "concluded": false});
    }
  }
  return resultado;
}

// Janela com um campo de texto, usada para dar e trocar títulos. Devolve o texto, ou null se a pessoa cancelar.
Future<String?> pedirTexto(
  BuildContext context,
  String pergunta, {
  String textoInicial = "",
}) {
  return showDialog<String>(
    context: context,
    builder: (context) =>
        DialogoTexto(pergunta: pergunta, textoInicial: textoInicial),
  );
}

// Pergunta antes de apagar, porque o DELETE não tem desfazer. Fechar a janela tocando fora conta como "não".
Future<bool> confirmarExclusao(BuildContext context, String pergunta) async {
  final resposta = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text("Apagar"),
      content: Text(pergunta),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text("Cancelar"),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text("Apagar", style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
  return resposta == true;
}

// É um StatefulWidget só para ter onde descartar o controlador: se fosse criado fora, ele seria descartado enquanto a janela ainda some na animação.
class DialogoTexto extends StatefulWidget {
  const DialogoTexto({
    super.key,
    required this.pergunta,
    this.textoInicial = "",
  });
  final String pergunta;
  final String textoInicial;

  @override
  State<DialogoTexto> createState() => _DialogoTextoState();
}

class _DialogoTextoState extends State<DialogoTexto> {
  final controlador = TextEditingController();

  @override
  void initState() {
    super.initState();
    controlador.text = widget.textoInicial;
  }

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.pergunta),
      content: TextField(
        controller: controlador,
        autofocus: true,
        decoration: const InputDecoration(hintText: "Título"),
        onSubmitted: (_) => Navigator.pop(context, controlador.text.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text("Cancelar"),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, controlador.text.trim()),
          child: const Text("Salvar"),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Login e cadastro (iguais aos trabalhos anteriores; o login agora abre as listas)
// ---------------------------------------------------------------------------

class TelaLogin extends StatefulWidget {
  const TelaLogin({super.key});

  @override
  State<TelaLogin> createState() => _TelaLoginState();
}

class _TelaLoginState extends State<TelaLogin> {
  final TextEditingController controladorEmail = TextEditingController();
  final TextEditingController controladorSenha = TextEditingController();
  String? mensagemErro;

  Future<void> fazerLogin() async {
    if (controladorEmail.text.trim() == "" || controladorSenha.text == "") {
      setState(() {
        mensagemErro = "Você precisa digitar um email e uma senha";
      });
      return;
    }
    final endereco = Uri.parse("$enderecoApi/rpc/fazer_login");
    final response = await http.post(
      endereco,
      body: jsonEncode({
        "email": controladorEmail.text.trim(),
        "senha": controladorSenha.text,
      }),
      headers: {"Content-Type": "application/json"},
    );
    if (!mounted) return;

    if (response.statusCode == 200) {
      final responseBody = jsonDecode(response.body);
      final token = responseBody["token"];
      final email = responseBody["email"];
      setState(() {
        mensagemErro = null;
      });
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => TelaListasTarefas(token: token, email: email),
        ),
      );
    } else if (response.statusCode == 401) {
      final message = jsonDecode(response.body)["message"];
      setState(() {
        mensagemErro = message;
        if (message == "Usuário não encontrado!") {
          mensagemErro = "$mensagemErro Cadastre-se abaixo!";
        }
      });
    } else {
      setState(() {
        mensagemErro = "Erro no login: ${response.statusCode}";
      });
    }
  }

  // Descarta os controladores quando a tela sai de vez, para liberar a memória.
  @override
  void dispose() {
    controladorEmail.dispose();
    controladorSenha.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: controladorEmail,
              decoration: InputDecoration(labelText: "Email"),
            ),
            TextField(
              controller: controladorSenha,
              decoration: InputDecoration(labelText: "Senha"),
              obscureText: true,
              onSubmitted: (_) => fazerLogin(),
            ),
            if (mensagemErro != null)
              Text(mensagemErro!, style: TextStyle(color: Colors.red)),
            const SizedBox(height: 24),
            ElevatedButton(onPressed: fazerLogin, child: const Text("Entrar")),
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const TelaCadastro()),
              ),
              child: const Text("Não tem conta? Cadastre-se!"),
            ),
          ],
        ),
      ),
    );
  }
}

class TelaCadastro extends StatefulWidget {
  const TelaCadastro({super.key});

  @override
  State<TelaCadastro> createState() => _TelaCadastroState();
}

class _TelaCadastroState extends State<TelaCadastro> {
  final TextEditingController controladorNome = TextEditingController();
  final TextEditingController controladorEmail = TextEditingController();
  final TextEditingController controladorCelular = TextEditingController();
  final TextEditingController controladorSenha = TextEditingController();
  final TextEditingController controladorConfirmarSenha =
      TextEditingController();
  String? mensagemErro;

  Future<void> fazerCadastro() async {
    if (controladorNome.text.trim() == "" ||
        controladorEmail.text.trim() == "" ||
        controladorSenha.text == "" ||
        controladorConfirmarSenha.text == "") {
      setState(() {
        mensagemErro = "Você precisa digitar os campos Nome, Email, Senha, Por favor confirme a senha";
      });
      return;
    }

    if (controladorConfirmarSenha.text != controladorSenha.text) {
      setState(() {
        mensagemErro = "Digite as mesmas senhas nos campos Senha e Por favor confirme a senha";
      });
      return;
    }
    if (controladorNome.text.trim().length < 3) {
      setState(() {
        mensagemErro = "O nome precisa ter ao menos tres caracteres!";
      });
      return;
    }
    if (!controladorEmail.text.contains("@")) {
      setState(() {
        mensagemErro = "Email está no formato errado!";
      });
      return;
    }

    if (!RegExp(r'^[0-9 ()+\-.]+$').hasMatch(controladorCelular.text.trim()) &&
        controladorCelular.text.trim() != "") {
      setState(() {
        mensagemErro = "Celular está no formato errado!";
      });
      return;
    }

    setState(() {
      mensagemErro = null;
    });
    final endereco = Uri.parse("$enderecoApi/rpc/registra_usuario");
    final response = await http.post(
      endereco,
      body: jsonEncode({
        "nome": controladorNome.text.trim(),
        "email": controladorEmail.text.trim(),
        "senha": controladorSenha.text,
        if (controladorCelular.text.trim() != "")
          "celular": controladorCelular.text.trim(),
      }),
      headers: {"Content-Type": "application/json"},
    );
    if (!mounted) return;

    if (response.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Cadastro realizado! Você pode fazer o login agora."),
        ),
      );
      Navigator.pop(context);
    } else if (response.statusCode == 400) {
      setState(() {
        mensagemErro = jsonDecode(response.body)["message"];
      });
    } else {
      setState(() {
        mensagemErro = "Erro no cadastro! Código: ${response.statusCode}";
      });
    }
  }

  // Descarta os controladores quando a tela sai de vez, para liberar a memória.
  @override
  void dispose() {
    controladorNome.dispose();
    controladorEmail.dispose();
    controladorCelular.dispose();
    controladorSenha.dispose();
    controladorConfirmarSenha.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Cadastro")),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: controladorNome,
              decoration: InputDecoration(labelText: "Nome"),
            ),
            TextField(
              controller: controladorEmail,
              decoration: InputDecoration(labelText: "Email"),
            ),
            TextField(
              controller: controladorCelular,
              decoration: InputDecoration(labelText: "Celular"),
            ),
            TextField(
              controller: controladorSenha,
              decoration: InputDecoration(labelText: "Senha"),
              obscureText: true,
            ),
            TextField(
              controller: controladorConfirmarSenha,
              decoration: InputDecoration(
                labelText: "Por favor confirme a senha",
              ),
              obscureText: true,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: fazerCadastro,
              child: const Text("Cadastrar"),
            ),
            if (mensagemErro != null)
              Text(mensagemErro!, style: TextStyle(color: Colors.red)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Menu lateral
// ---------------------------------------------------------------------------

// O menu aparece em todas as telas depois do login, então fica num widget só. É Stateless porque não guarda nada que muda: só desenha a gaveta e troca de tela.
class MenuLateral extends StatelessWidget {
  const MenuLateral({super.key, required this.token, required this.email});
  final String token;
  final String email;

  // pushReplacement em todos os itens para a pilha não crescer a cada troca de tela. O pop antes fecha a gaveta, que também é uma camada da pilha.
  void trocarDeTela(BuildContext context, Widget novaTela) {
    Navigator.pop(context);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => novaTela),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: ListView(
        children: [
          DrawerHeader(
            decoration: BoxDecoration(color: Colors.indigo.shade100),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text("Logado como\n$email"),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.checklist),
            title: const Text("Listas de Tarefas"),
            // Uma tela nova roda o initState de novo e recarrega do servidor, então aparecem as listas que vieram do chat.
            onTap: () => trocarDeTela(
              context,
              TelaListasTarefas(token: token, email: email),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.forum),
            title: const Text("Chats"),
            onTap: () =>
                trocarDeTela(context, TelaChats(token: token, email: email)),
          ),
          ListTile(
            leading: const Icon(Icons.chat),
            title: const Text("Chat mais recente"),
            // Sem conversaId, a TelaChat abre a conversa mais recente (o item "Chat" do Trabalho 07).
            onTap: () =>
                trocarDeTela(context, TelaChat(token: token, email: email)),
          ),
          ListTile(
            leading: const Icon(Icons.add_comment),
            title: const Text("Iniciar Outra Conversa"),
            onTap: () => trocarDeTela(
              context,
              TelaChat(token: token, email: email, novaConversa: true),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text("Logout"),
            // A API não tem logout: o token só existe no app, então sair é deixar a tela que o guardava.
            onTap: () => trocarDeTela(context, const TelaLogin()),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Lista de chats
// ---------------------------------------------------------------------------

class TelaChats extends StatefulWidget {
  const TelaChats({super.key, required this.token, required this.email});
  final String token;
  final String email;

  @override
  State<TelaChats> createState() => _TelaChatsState();
}

class _TelaChatsState extends State<TelaChats> {
  // null enquanto a primeira resposta não chega, para diferenciar "carregando" de "não há nenhum chat".
  List<dynamic>? conversas;

  @override
  void initState() {
    super.initState();
    carregarConversas();
  }

  String tituloDoChat(dynamic conversa) {
    final titulo = lerTitulo(conversa["atributos"]);
    return titulo.isNotEmpty
        ? titulo
        : "Chat de ${formatarData(conversa["criacao"])}";
  }

  Future<void> carregarConversas() async {
    // Só os campos que a lista mostra: sem as mensagens, a resposta fica bem menor.
    final response = await http.get(
      Uri.parse(
        "$enderecoApi/conversas?select=id,criacao,ultima_alteracao,atributos",
      ),
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (response.statusCode != 200) {
      mostrarErroApi(context, response);
      return;
    }
    setState(() {
      conversas = jsonDecode(response.body);
    });
  }

  // Abrir e retomar são a mesma coisa: a TelaChat lê a conversa pelo id e continua de onde parou.
  void abrirChat(String id) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) =>
            TelaChat(token: widget.token, email: widget.email, conversaId: id),
      ),
    );
  }

  Future<void> criarChat() async {
    final titulo = await pedirTexto(context, "Título do novo chat");
    // null quer dizer que a pessoa cancelou.
    if (titulo == null || !mounted) return;
    // O POST /conversas (em vez do /rpc/cria_conversa) já cria com o título nos atributos. Sem título, os atributos ficam vazios e a lista mostra a data.
    final response = await http.post(
      Uri.parse("$enderecoApi/conversas"),
      headers: cabecalhosApiComRetorno(widget.token),
      body: jsonEncode({
        "atributos": {if (titulo.isNotEmpty) "titulo": titulo},
      }),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    // Com o Prefer, a resposta é uma lista com a linha criada.
    final List<dynamic> criadas = jsonDecode(response.body);
    abrirChat(criadas[0]["id"]);
  }

  Future<void> renomearChat(dynamic conversa) async {
    final titulo = await pedirTexto(
      context,
      "Novo título do chat",
      textoInicial: lerTitulo(conversa["atributos"]),
    );
    if (titulo == null || !mounted) return;
    final novosAtributos = atributosComTitulo(conversa["atributos"], titulo);
    // Filtro pelo id: sem ele, o PATCH alteraria todas as conversas.
    final response = await http.patch(
      Uri.parse("$enderecoApi/conversas?id=eq.${conversa["id"]}"),
      headers: cabecalhosApi(widget.token),
      body: jsonEncode({"atributos": novosAtributos}),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    // Só muda na tela depois da confirmação do servidor.
    setState(() {
      conversa["atributos"] = novosAtributos;
    });
  }

  Future<void> apagarChat(dynamic conversa) async {
    final confirmou = await confirmarExclusao(
      context,
      "Apagar o chat \"${tituloDoChat(conversa)}\" e todas as mensagens?",
    );
    if (!confirmou || !mounted) return;
    // Filtro pelo id: sem ele, o DELETE apagaria todas as conversas.
    final response = await http.delete(
      Uri.parse("$enderecoApi/conversas?id=eq.${conversa["id"]}"),
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    setState(() {
      conversas!.remove(conversa);
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text("Chat apagado.")));
  }

  Widget construirCorpo() {
    if (conversas == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (conversas!.isEmpty) {
      return const Center(
        child: Text("Nenhum chat ainda. Toque em \"Novo chat\" para começar."),
      );
    }
    return ListView.builder(
      // O espaço embaixo evita que o botão flutuante cubra o último chat.
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 80),
      itemCount: conversas!.length,
      itemBuilder: (context, index) {
        final conversa = conversas![index];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.chat_bubble_outline),
            title: Text(tituloDoChat(conversa)),
            subtitle: Text(
              "Última mensagem: ${formatarData(conversa["ultima_alteracao"])}",
            ),
            onTap: () => abrirChat(conversa["id"]),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: "Renomear",
                  icon: const Icon(Icons.edit),
                  onPressed: () => renomearChat(conversa),
                ),
                IconButton(
                  tooltip: "Apagar",
                  icon: const Icon(Icons.delete),
                  onPressed: () => apagarChat(conversa),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Chats")),
      drawer: MenuLateral(token: widget.token, email: widget.email),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: criarChat,
        icon: const Icon(Icons.add_comment),
        label: const Text("Novo chat"),
      ),
      body: construirCorpo(),
    );
  }
}

// ---------------------------------------------------------------------------
// Chat
// ---------------------------------------------------------------------------

class TelaChat extends StatefulWidget {
  const TelaChat({
    super.key,
    required this.token,
    required this.email,
    this.conversaId,
    this.novaConversa = false,
  });
  final String token;
  final String email;
  // O chat escolhido na lista. null abre a conversa mais recente.
  final String? conversaId;
  // true quando a tela vem do "Iniciar outra conversa": cria a conversa antes de mostrar.
  final bool novaConversa;

  @override
  State<TelaChat> createState() => _TelaChatState();
}

class _TelaChatState extends State<TelaChat> {
  // Não é final: a cada leitura a conversa inteira chega de novo e substitui a anterior.
  List<dynamic> mensagens = [];
  // Começa com o id recebido (ou null) e é preenchido quando a conversa é lida ou criada; é o id que vai no envia_resposta.
  String? conversaId;
  String tituloConversa = "";
  // Trava o envio enquanto o ChatGPT responde, porque só pode haver uma resposta para cada pergunta.
  bool esperandoResposta = false;
  final controlador = TextEditingController();
  // Para descer a lista até a última mensagem quando chega uma nova.
  final rolagem = ScrollController();

  @override
  void initState() {
    super.initState();
    conversaId = widget.conversaId;
    if (widget.novaConversa) {
      criarConversa();
    } else {
      carregarConversa();
    }
  }

  @override
  void dispose() {
    controlador.dispose();
    rolagem.dispose();
    super.dispose();
  }

  // A mensagem nova só entra na lista no próximo quadro, então espera ele ser desenhado antes de rolar.
  void descerAteOFim() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (rolagem.hasClients) {
        rolagem.animateTo(
          rolagem.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> carregarConversa() async {
    // Com id, lê só aquele chat. Sem id, a API devolve todos, do mais recente para o mais antigo, e o [0] é o atual.
    final endereco = Uri.parse(
      conversaId == null
          ? "$enderecoApi/conversas"
          : "$enderecoApi/conversas?id=eq.$conversaId",
    );
    final response = await http.get(
      endereco,
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (response.statusCode != 200) {
      mostrarErroApi(context, response);
      return;
    }
    final List<dynamic> conteudo = jsonDecode(response.body);
    if (conteudo.isEmpty) {
      if (conversaId == null) {
        // Ainda não há nenhum chat: cria um, e o criarConversa chama este método de novo.
        criarConversa();
      } else {
        // O id não é mais de um chat (por exemplo, foi apagado em outra aba).
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Este chat não existe mais.")),
        );
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) =>
                TelaChats(token: widget.token, email: widget.email),
          ),
        );
      }
      return;
    }
    setState(() {
      conversaId = conteudo[0]["id"];
      mensagens = conteudo[0]["mensagens"] ?? [];
      tituloConversa = lerTitulo(conteudo[0]["atributos"]);
    });
    descerAteOFim();
  }

  Future<void> criarConversa() async {
    final endereco = Uri.parse("$enderecoApi/rpc/cria_conversa");
    // O PostgREST lê o corpo como os argumentos da função; esta não tem nenhum, então vai um objeto vazio.
    final response = await http.post(
      endereco,
      headers: cabecalhosApi(widget.token),
      body: jsonEncode({}),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    // A resposta é só o id (um texto JSON). A conversa, já com a saudação, é lida de novo por ele, e só no sucesso, para uma falha não virar um ciclo de criar e ler.
    if (response.statusCode == 200) {
      conversaId = jsonDecode(response.body);
      carregarConversa();
    } else {
      mostrarErroApi(context, response);
    }
  }

  Future<void> enviarMensagem() async {
    final texto = controlador.text.trim();
    // Sem conversaId a conversa ainda não foi lida, e não há para onde mandar.
    if (texto.isEmpty || conversaId == null) return;

    // A mensagem aparece antes da resposta, porque o ChatGPT demora alguns segundos. Fica no mesmo formato da API para o ListView desenhar igual.
    setState(() {
      esperandoResposta = true;
      mensagens.add({"papel": "usuario", "conteudo": texto});
      controlador.clear();
    });
    descerAteOFim();

    final endereco = Uri.parse("$enderecoApi/rpc/envia_resposta");
    final response = await http.post(
      endereco,
      headers: cabecalhosApi(widget.token),
      body: jsonEncode({"conversa_id": conversaId, "resposta": texto}),
    );
    if (!mounted) return;
    // Destrava antes de olhar o status: se fosse só no 200, um erro deixaria o botão travado para sempre.
    setState(() {
      esperandoResposta = false;
    });
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (response.statusCode != 200) {
      mostrarErroApi(context, response);
      return;
    }

    // A resposta é um objeto com uma de duas chaves: pergunta ou tarefas.
    final Map<String, dynamic> respostaApi = jsonDecode(response.body);
    if (respostaApi.containsKey("pergunta")) {
      final String pergunta = respostaApi["pergunta"];
      setState(() {
        mensagens.add({"papel": "assistente", "conteudo": pergunta});
      });
      descerAteOFim();
      // Quando o ChatGPT falha, a API não devolve erro: manda esta pergunta. A conversa não anda mais, então sugere começar outra.
      if (pergunta.startsWith("Houve algum erro interno")) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "O ChatGPT teve um problema com esta conversa. Inicie outra conversa.",
            ),
            duration: const Duration(seconds: 10),
            action: SnackBarAction(
              label: "Iniciar outra conversa",
              onPressed: () {
                // Sem o id, o criarConversa cria uma nova e lê a nova.
                conversaId = null;
                criarConversa();
              },
            ),
          ),
        );
      }
    } else if (respostaApi.containsKey("tarefas")) {
      final List<String> tarefasSugeridas = List<String>.from(
        respostaApi["tarefas"],
      );
      setState(() {
        mensagens.add({
          "papel": "assistente",
          "conteudo":
              "Lista de tarefas sugerida:\n• ${tarefasSugeridas.join("\n• ")}",
        });
      });
      descerAteOFim();
      perguntarOQueFazerComTarefas(tarefasSugeridas);
    }
  }

  Future<void> perguntarOQueFazerComTarefas(
    List<String> tarefasSugeridas,
  ) async {
    // O showDialog devolve o valor que o botão passa ao Navigator.pop; se a pessoa fechar tocando fora, devolve null e o chat continua.
    final escolha = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("O ChatGPT montou uma lista de tarefas"),
        content: SingleChildScrollView(
          child: Text(
            "O que você quer fazer com ela?\n\n• ${tarefasSugeridas.join("\n• ")}",
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, "continuar"),
            child: const Text("Continuar o chat"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, "nova"),
            child: const Text("Criar uma lista nova"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, "substituir"),
            child: const Text("Substituir uma lista (apaga as tarefas dela)"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, "acrescentar"),
            child: const Text("Adicionar a uma lista existente"),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (escolha == "nova") {
      criarListaComTarefas(tarefasSugeridas);
    } else if (escolha == "substituir" || escolha == "acrescentar") {
      final lista = await escolherLista();
      if (lista == null || !mounted) return;
      atualizarListaComTarefas(
        lista,
        tarefasSugeridas,
        substituir: escolha == "substituir",
      );
    }
  }

  // Busca as listas e deixa a pessoa escolher uma. Devolve a linha inteira (com o valor, para poder acrescentar), ou null.
  Future<dynamic> escolherLista() async {
    final response = await http.get(
      Uri.parse("$enderecoApi/tarefasv2"),
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return null;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return null;
    }
    if (response.statusCode != 200) {
      mostrarErroApi(context, response);
      return null;
    }
    final List<dynamic> listas = jsonDecode(response.body);
    if (listas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Você ainda não tem listas. Escolha \"Criar uma lista nova\".",
          ),
        ),
      );
      return null;
    }
    return showDialog<dynamic>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text("Escolha a lista"),
        // O for dentro da lista cria uma opção para cada lista de tarefas.
        children: [
          for (final lista in listas)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, lista),
              child: Text(tituloDaLista(lista)),
            ),
        ],
      ),
    );
  }

  Future<void> criarListaComTarefas(List<String> tarefasSugeridas) async {
    final titulo = await pedirTexto(
      context,
      "Título da nova lista",
      textoInicial: tituloConversa.isNotEmpty
          ? tituloConversa
          : "Lista do chat",
    );
    if (titulo == null || !mounted) return;
    final response = await http.post(
      Uri.parse("$enderecoApi/tarefasv2"),
      headers: cabecalhosApiComRetorno(widget.token),
      body: jsonEncode({
        "valor": juntarTarefas([], tarefasSugeridas),
        // O conversa_id guarda de qual chat a lista veio.
        "atributos": {"titulo": titulo, "conversa_id": conversaId},
      }),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    // Com o Prefer, a resposta é uma lista com a linha criada, já com o id.
    final List<dynamic> criadas = jsonDecode(response.body);
    abrirLista(criadas[0], "Lista criada!");
  }

  Future<void> atualizarListaComTarefas(
    dynamic lista,
    List<String> tarefasSugeridas, {
    required bool substituir,
  }) async {
    // Substituir começa do zero; acrescentar parte das tarefas que a lista já tem.
    final List<dynamic> atuais = (!substituir && lista["valor"] is List)
        ? lista["valor"]
        : [];
    // Filtro pelo id: sem ele, o PATCH alteraria todas as listas.
    final response = await http.patch(
      Uri.parse("$enderecoApi/tarefasv2?id=eq.${lista["id"]}"),
      headers: cabecalhosApi(widget.token),
      body: jsonEncode({"valor": juntarTarefas(atuais, tarefasSugeridas)}),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    abrirLista(lista, "Lista atualizada!");
  }

  // Leva para a lista para a pessoa ver o resultado; a tela nova carrega as tarefas do servidor.
  void abrirLista(dynamic lista, String aviso) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(aviso)));
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => TelaTarefas(
          token: widget.token,
          email: widget.email,
          listaId: lista["id"],
          titulo: tituloDaLista(lista),
        ),
      ),
    );
  }

  // Assistente à esquerda e usuário à direita, com cores diferentes, como num aplicativo de mensagens.
  Widget construirMensagem(dynamic mensagem) {
    final doUsuario = mensagem["papel"] == "usuario";
    return Align(
      alignment: doUsuario ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        // Sem limite, uma mensagem longa ocuparia a largura toda e não daria para ver de que lado ela está.
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: doUsuario ? Colors.indigo.shade100 : Colors.grey.shade300,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text("${mensagem["conteudo"]}"),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tituloConversa.isNotEmpty ? tituloConversa : "Chat"),
      ),
      drawer: MenuLateral(token: widget.token, email: widget.email),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: rolagem,
              padding: const EdgeInsets.all(8),
              itemCount: mensagens.length,
              itemBuilder: (context, index) =>
                  construirMensagem(mensagens[index]),
            ),
          ),
          // Mostra que a resposta está a caminho, já que ela demora alguns segundos.
          if (esperandoResposta) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  // O maxLength impede passar dos 140 caracteres que a API aceita.
                  child: TextField(
                    controller: controlador,
                    maxLength: 140,
                    decoration: const InputDecoration(
                      hintText: "Digite sua mensagem",
                    ),
                    onSubmitted: (_) {
                      if (!esperandoResposta) enviarMensagem();
                    },
                  ),
                ),
                // onPressed null desabilita o botão enquanto a resposta não chega.
                IconButton(
                  onPressed: esperandoResposta ? null : enviarMensagem,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Lista de listas de tarefas
// ---------------------------------------------------------------------------

class TelaListasTarefas extends StatefulWidget {
  const TelaListasTarefas({
    super.key,
    required this.token,
    required this.email,
  });
  final String token;
  final String email;

  @override
  State<TelaListasTarefas> createState() => _TelaListasTarefasState();
}

class _TelaListasTarefasState extends State<TelaListasTarefas> {
  // null enquanto a primeira resposta não chega, para diferenciar "carregando" de "não há nenhuma lista".
  List<dynamic>? listas;

  @override
  void initState() {
    super.initState();
    carregarListas();
  }

  // O valor é JSON livre; só conta se ele for mesmo uma lista de tarefas.
  String resumoDaLista(dynamic lista) {
    final valor = lista["valor"];
    if (valor is! List) return "Sem tarefas";
    final concluidas = valor
        .where((t) => t is Map && t["concluded"] == true)
        .length;
    final pendentes = valor.length - concluidas;
    return "$pendentes pendente(s), $concluidas concluída(s)";
  }

  Future<void> carregarListas() async {
    final response = await http.get(
      Uri.parse("$enderecoApi/tarefasv2"),
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (response.statusCode != 200) {
      mostrarErroApi(context, response);
      return;
    }
    setState(() {
      listas = jsonDecode(response.body);
    });
  }

  void abrirLista(dynamic lista) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => TelaTarefas(
          token: widget.token,
          email: widget.email,
          listaId: lista["id"],
          titulo: tituloDaLista(lista),
        ),
      ),
    );
  }

  Future<void> criarLista() async {
    final titulo = await pedirTexto(context, "Título da nova lista");
    // null quer dizer que a pessoa cancelou.
    if (titulo == null || !mounted) return;
    // O email pode ficar de fora: a API usa o do token.
    final response = await http.post(
      Uri.parse("$enderecoApi/tarefasv2"),
      headers: cabecalhosApiComRetorno(widget.token),
      body: jsonEncode({
        "valor": [],
        "atributos": {"titulo": titulo},
      }),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    // Com o Prefer, a resposta é uma lista com a linha criada, já com o id.
    final List<dynamic> criadas = jsonDecode(response.body);
    abrirLista(criadas[0]);
  }

  Future<void> renomearLista(dynamic lista) async {
    final titulo = await pedirTexto(
      context,
      "Novo título da lista",
      textoInicial: lerTitulo(lista["atributos"]),
    );
    if (titulo == null || !mounted) return;
    final novosAtributos = atributosComTitulo(lista["atributos"], titulo);
    // Filtro pelo id: sem ele, o PATCH alteraria todas as listas.
    final response = await http.patch(
      Uri.parse("$enderecoApi/tarefasv2?id=eq.${lista["id"]}"),
      headers: cabecalhosApi(widget.token),
      body: jsonEncode({"atributos": novosAtributos}),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    // Só muda na tela depois da confirmação do servidor.
    setState(() {
      lista["atributos"] = novosAtributos;
    });
  }

  Future<void> apagarLista(dynamic lista) async {
    final confirmou = await confirmarExclusao(
      context,
      "Apagar a lista \"${tituloDaLista(lista)}\" e todas as tarefas dela?",
    );
    if (!confirmou || !mounted) return;
    // Filtro pelo id: sem ele, o DELETE apagaria todas as listas.
    final response = await http.delete(
      Uri.parse("$enderecoApi/tarefasv2?id=eq.${lista["id"]}"),
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
      return;
    }
    setState(() {
      listas!.remove(lista);
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text("Lista apagada.")));
  }

  Widget construirCorpo() {
    if (listas == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (listas!.isEmpty) {
      return const Center(
        child: Text(
          "Nenhuma lista ainda. Toque em \"Nova lista\" ou peça uma ao chat.",
        ),
      );
    }
    return ListView.builder(
      // O espaço embaixo evita que o botão flutuante cubra a última lista.
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 80),
      itemCount: listas!.length,
      itemBuilder: (context, index) {
        final lista = listas![index];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.checklist),
            title: Text(tituloDaLista(lista)),
            subtitle: Text(resumoDaLista(lista)),
            onTap: () => abrirLista(lista),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: "Renomear",
                  icon: const Icon(Icons.edit),
                  onPressed: () => renomearLista(lista),
                ),
                IconButton(
                  tooltip: "Apagar",
                  icon: const Icon(Icons.delete),
                  onPressed: () => apagarLista(lista),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Listas de Tarefas")),
      drawer: MenuLateral(token: widget.token, email: widget.email),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: criarLista,
        icon: const Icon(Icons.playlist_add),
        label: const Text("Nova lista"),
      ),
      body: construirCorpo(),
    );
  }
}

// ---------------------------------------------------------------------------
// Uma lista de tarefas (a tela dos trabalhos 03 a 07, agora presa a um id do /tarefasv2)
// ---------------------------------------------------------------------------

class Tarefa {
  String texto;
  bool concluded = false;
  bool excluindo = false;

  Tarefa(this.texto);

  Map<String, dynamic> paraJson() {
    return {"texto": texto, "concluded": concluded};
  }
}

class TelaTarefas extends StatefulWidget {
  const TelaTarefas({
    super.key,
    required this.token,
    required this.email,
    required this.listaId,
    required this.titulo,
  });
  final String token;
  final String email;
  // A lista já existe no servidor quando a tela abre (foi criada na lista de listas ou pelo chat), então salvar é sempre um PATCH por este id.
  final String listaId;
  final String titulo;
  @override
  State<TelaTarefas> createState() => _TelaTarefasState();
}

class _TelaTarefasState extends State<TelaTarefas> {
  final List<Tarefa> tarefas = [];
  final TextEditingController controlador = TextEditingController();
  // a chave é o texto da tarefa, para o desfazer cancelar o temporizador certo
  final Map<String, Timer> temporizadores = {};
  // O AnimatedList guarda a própria contagem de itens, então cada insert e remove na lista precisa ser avisado por esta chave.
  final GlobalKey<AnimatedListState> chaveLista =
      GlobalKey<AnimatedListState>();
  // null quer dizer que nenhuma tarefa está voando; o topAtual é a altura atual da cópia.
  Tarefa? tarefaMudandoDeLugar;
  double topAtual = 0.0;

  @override
  void initState() {
    super.initState();
    carregarTarefas();
  }

  void incluirTarefa() {
    final texto = controlador.text.trim();
    if (texto.isEmpty) return;
    if (tarefas.any((t) => t.texto == texto)) return;
    setState(() {
      // As novas entram no fim das pendentes; como as pendentes vêm sempre primeiro, a quantidade delas é a posição onde esse grupo termina.
      final taskPosition = tarefas.where((t) => !t.concluded).length;
      tarefas.insert(taskPosition, Tarefa(texto));
      chaveLista.currentState!.insertItem(taskPosition);
    });
    salvarTarefas();
    controlador.clear();
  }

  void alternarConclusao(Tarefa tarefa) {
    setState(() {
      tarefa.concluded = !tarefa.concluded;
      final posicaoTarefa = tarefas.indexOf(tarefa);
      tarefas.removeAt(posicaoTarefa);
      chaveLista.currentState!.removeItem(
        posicaoTarefa,
        (context, animation) => construirItem(tarefa, posicaoTarefa, animation),
        duration: duracaoAnimacoes,
      );
      // Reinsere na fronteira entre pendentes e concluídas; a mesma conta serve para concluir e para desconcluir.
      final concludedPosition = tarefas.where((t) => !t.concluded).length;
      tarefas.insert(concludedPosition, tarefa);
      chaveLista.currentState!.insertItem(
        concludedPosition,
        duration: duracaoAnimacoes,
      );
      // Se a posição não muda, o top não muda, não há animação e o onEnd nunca apagaria a cópia; por isso só voa quando muda de lugar.
      if (tarefa.concluded && posicaoTarefa != concludedPosition) {
        // Início do voo: a cópia aparece no lugar antigo (A) e é desenhada assim no próximo quadro.
        tarefaMudandoDeLugar = tarefa;
        topAtual = posicaoTarefa * alturaItensLista;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // Só depois que o quadro com a cópia em A foi desenhado, ela recebe o destino (B) e desliza.
          setState(() {
            topAtual = concludedPosition * alturaItensLista;
          });
        });
      }
    });
    salvarTarefas();
  }

  void marcarExclusao(Tarefa tarefa) {
    // Se a tarefa já está em exclusão, não cria um segundo temporizador.
    if (tarefa.excluindo) {
      return;
    }

    setState(() {
      tarefa.excluindo = true;
    });

    temporizadores[tarefa.texto] = Timer(const Duration(seconds: 3), () {
      setState(() {
        final tarefaRemovidaPosicao = tarefas.indexOf(tarefa);
        tarefas.removeAt(tarefaRemovidaPosicao);
        chaveLista.currentState!.removeItem(
          tarefaRemovidaPosicao,
          (context, animation) =>
              construirItem(tarefa, tarefaRemovidaPosicao, animation),
          duration: duracaoAnimacoes,
        );
        temporizadores.remove(tarefa.texto);
      });
      // Salva só quando a tarefa sai de verdade; no clique ela ainda está na lista e pode ser desfeita.
      salvarTarefas();
    });
  }

  void desfazerExclusao(Tarefa tarefa) {
    setState(() {
      temporizadores[tarefa.texto]?.cancel();
      temporizadores.remove(tarefa.texto);
      tarefa.excluindo = false;
    });
  }

  Future<void> carregarTarefas() async {
    final endereco = Uri.parse(
      "$enderecoApi/tarefasv2?id=eq.${widget.listaId}",
    );
    final response = await http.get(
      endereco,
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (response.statusCode != 200) {
      mostrarErroApi(context, response);
      return;
    }
    List<dynamic> responseBody = jsonDecode(response.body);
    // A resposta é uma lista de linhas; vazia quer dizer que esta lista não existe mais (por exemplo, foi apagada em outra aba).
    if (responseBody.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Esta lista não existe mais.")),
      );
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) =>
              TelaListasTarefas(token: widget.token, email: widget.email),
        ),
      );
      return;
    }
    final tarefasServidor = responseBody[0]["valor"];
    // O valor é JSON livre: só carrega se for uma lista, e só os itens no formato {texto, concluded}.
    if (tarefasServidor is! List) return;
    setState(() {
      for (final item in tarefasServidor) {
        if (item is Map &&
            item["texto"] is String &&
            !tarefas.any((t) => t.texto == item["texto"])) {
          Tarefa t = Tarefa(item["texto"]);
          t.concluded = item["concluded"] == true;
          tarefas.add(t);
          // O AnimatedList nasceu vazio antes de a resposta chegar e só lê o initialItemCount uma vez; cada tarefa carregada precisa ser avisada.
          chaveLista.currentState!.insertItem(
            tarefas.length - 1,
            duration: duracaoAnimacoes,
          );
        }
      }
    });
  }

  Future<void> salvarTarefas() async {
    final listaDeTarefas = tarefas.map((t) => t.paraJson()).toList();
    // Filtro pelo id: sem ele, o PATCH alteraria todas as listas.
    final endereco = Uri.parse(
      "$enderecoApi/tarefasv2?id=eq.${widget.listaId}",
    );
    final response = await http.patch(
      endereco,
      body: jsonEncode({"valor": listaDeTarefas}),
      headers: cabecalhosApi(widget.token),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (!deuCerto(response)) {
      mostrarErroApi(context, response);
    }
  }

  // O mesmo item é desenhado em três lugares (a lista, a saída do removeItem e a cópia que voa), então fica numa função só.
  Widget construirItem(
    Tarefa tarefa,
    int index,
    Animation<double> animation, {
    bool ehCopia = false,
  }) {
    return SizeTransition(
      sizeFactor: animation,
      child: SizedBox(
        height: alturaItensLista,
        // Esconde a tarefa de verdade enquanto a cópia voa; invisível, ela ainda ocupa o espaço que abre e fecha.
        child: Opacity(
          opacity: (!ehCopia && tarefa == tarefaMudandoDeLugar) ? 0 : 1,
          child: Dismissible(
            key: ValueKey(tarefa.texto),
            background: Container(
              margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 24),

              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(20),
                color: Colors.green,
              ),
              child: const Icon(Icons.beenhere),
            ),
            secondaryBackground: Container(
              margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 24),

              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(20),
                color: Colors.red,
              ),
              child: const Icon(Icons.backspace),
            ),
            // Sempre devolve false para o item continuar na tela: a exclusão espera o temporizador e a conclusão só muda a posição.
            confirmDismiss: (direcao) async {
              if (direcao == DismissDirection.endToStart) {
                marcarExclusao(tarefa);
              } else if (!tarefa.concluded) {
                alternarConclusao(tarefa);
              }

              return false;
            },
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(),
                borderRadius: BorderRadius.circular(20),
                // O vermelho da exclusão tem prioridade sobre as cores alternadas.
                color: tarefa.excluindo
                    ? Colors.red.shade400
                    : index % 2 == 0
                    ? Colors.indigo.shade100
                    : Colors.purpleAccent.shade100,
              ),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),

              child: ListTile(
                title: Text(
                  tarefa.texto,
                  style: TextStyle(
                    decoration: tarefa.concluded
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                  ),
                ),
                leading: Checkbox(
                  value: tarefa.concluded,
                  onChanged: (_) => alternarConclusao(tarefa),
                ),
                trailing: tarefa.excluindo
                    ? IconButton(
                        icon: Icon(Icons.undo),
                        onPressed: () => desfazerExclusao(tarefa),
                      )
                    : IconButton(
                        icon: Icon(Icons.delete),
                        onPressed: () => marcarExclusao(tarefa),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Cancela os temporizadores pendentes para nenhum disparar depois que a tela sair.
  @override
  void dispose() {
    for (final t in temporizadores.values) {
      t.cancel();
    }
    temporizadores.clear();
    controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.titulo)),
      drawer: MenuLateral(token: widget.token, email: widget.email),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Campo e botão lado a lado; o Expanded faz o campo ocupar o espaço que sobra.
            Row(
              children: [
                Expanded(
                  child: Card(
                    elevation: 4,
                    child: TextField(
                      controller: controlador,
                      onSubmitted: (_) => incluirTarefa(),
                      decoration: const InputDecoration(
                        hintText: "Digite uma tarefa!",
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 16),
                      ),
                    ),
                  ),
                ),
                ElevatedButton(
                  onPressed: incluirTarefa,
                  child: const Text("Incluir"),
                ),
              ],
            ),

            const SizedBox(height: 16),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey),
                  borderRadius: BorderRadius.circular(40),
                  color: Colors.cyan.shade100,
                ),
                child: Stack(
                  children: [
                    AnimatedList(
                      initialItemCount: tarefas.length,
                      key: chaveLista,
                      itemBuilder: (context, index, animation) {
                        final tarefa = tarefas[index];
                        return construirItem(tarefa, index, animation);
                      },
                    ),
                    if (tarefaMudandoDeLugar != null)
                      AnimatedPositioned(
                        top: topAtual,
                        left: 0,
                        right: 0,
                        height: alturaItensLista,
                        duration: duracaoAnimacoes,
                        onEnd: () => setState(() {
                          tarefaMudandoDeLugar = null;
                        }),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.0, end: 1.0),
                          duration: duracaoAnimacoes,
                          builder: (context, progresso, child) =>
                              Transform.rotate(
                                // O seno vai de 0 ao máximo e volta a 0: a cópia inclina no meio do caminho e chega alinhada.
                                angle: sin(progresso * pi) * 0.2,
                                child: child,
                              ),
                          child: construirItem(
                            tarefaMudandoDeLugar!,
                            0,
                            const AlwaysStoppedAnimation(1.0),
                            ehCopia: true,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
