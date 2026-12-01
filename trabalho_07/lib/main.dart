import 'package:flutter/material.dart';

import 'dart:async';

import 'package:http/http.dart' as http;

import 'dart:convert';

import 'dart:math';

const enderecoApi = String.fromEnvironment("API");
// Altura fixa para que o top de qualquer posição seja posição × altura.
const alturaItensLista = 100.0;
const duracaoAnimacoes = Duration(seconds: 1);

// O app começa pelo login; a lista só abre depois de um token válido.
void main() => runApp(const MaterialApp(home: TelaLogin()));

// Usada pelas duas telas quando o token vence (401). Fica fora das classes para as duas enxergarem, e por isso recebe o context de quem chama.
// O pushReplacement tira a tela atual da pilha, sem deixar seta para voltar.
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
          builder: (context) => TelaTarefas(token: token, email: email),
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

// O menu aparece nas duas telas, então fica num widget só. É Stateless porque não guarda nada que muda: só desenha a gaveta e troca de tela.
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
          ListTile(
            leading: const Icon(Icons.checklist),
            title: const Text("Lista de Tarefas"),
            // Uma TelaTarefas nova roda o initState de novo e recarrega a lista, então aparecem as tarefas que vieram do chat.
            onTap: () =>
                trocarDeTela(context, TelaTarefas(token: token, email: email)),
          ),
          ListTile(
            leading: const Icon(Icons.chat),
            title: const Text("Chat"),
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

class TelaChat extends StatefulWidget {
  const TelaChat({
    super.key,
    required this.token,
    required this.email,
    this.novaConversa = false,
  });
  final String token;
  final String email;
  // true quando a tela vem do "Iniciar outra conversa": cria a conversa antes de mostrar.
  final bool novaConversa;

  @override
  State<TelaChat> createState() => _TelaChatState();
}

class _TelaChatState extends State<TelaChat> {
  // Não é final: a cada leitura de /conversas a conversa inteira chega de novo e substitui a anterior.
  List<dynamic> mensagens = [];
  // null até a /conversas responder; é o id que vai no envia_resposta.
  String? conversaId;
  // Trava o envio enquanto o ChatGPT responde, porque só pode haver uma resposta para cada pergunta.
  bool esperandoResposta = false;
  final controlador = TextEditingController();
  // Para descer a lista até a última mensagem quando chega uma nova.
  final rolagem = ScrollController();

  @override
  void initState() {
    super.initState();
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
    final endereco = Uri.parse("$enderecoApi/conversas");
    final response = await http.get(
      endereco,
      headers: {"Authorization": "Bearer ${widget.token}"},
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
    // Lista vazia: ainda não há conversa. O criarConversa cria uma e chama este método de novo.
    if (conteudo.isEmpty) {
      criarConversa();
      return;
    }
    // As conversas vêm da mais recente para a mais antiga, então a [0] é a atual.
    setState(() {
      conversaId = conteudo[0]["id"];
      mensagens = conteudo[0]["mensagens"];
    });
    descerAteOFim();
  }

  Future<void> criarConversa() async {
    final endereco = Uri.parse("$enderecoApi/rpc/cria_conversa");
    // O PostgREST lê o corpo como os argumentos da função; esta não tem nenhum, então vai um objeto vazio.
    final response = await http.post(
      endereco,
      headers: {
        "Authorization": "Bearer ${widget.token}",
        "Content-Type": "application/json",
      },
      body: jsonEncode({}),
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    // A resposta traz só o id. A conversa (já com a saudação) é lida de novo, e só no sucesso, para uma falha não virar um ciclo de criar e ler.
    if (response.statusCode == 200) {
      carregarConversa();
    } else {
      mostrarErroApi(context, response);
    }
  }

  Future<void> enviarMensagem() async {
    final texto = controlador.text.trim();
    // Sem conversaId a /conversas ainda não respondeu, e não há para onde mandar.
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
      headers: {
        "Authorization": "Bearer ${widget.token}",
        "Content-Type": "application/json",
      },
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
              onPressed: criarConversa,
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
            onPressed: () => Navigator.pop(context, "substituir"),
            child: const Text("Criar lista nova (apaga as anteriores)"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, "acrescentar"),
            child: const Text("Adicionar à lista atual"),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (escolha == "substituir") {
      salvarTarefasSugeridas(tarefasSugeridas, substituir: true);
    } else if (escolha == "acrescentar") {
      salvarTarefasSugeridas(tarefasSugeridas, substituir: false);
    }
  }

  Future<void> salvarTarefasSugeridas(
    List<String> tarefasSugeridas, {
    required bool substituir,
  }) async {
    final cabecalhos = {
      "Content-Type": "application/json",
      "Authorization": "Bearer ${widget.token}",
    };

    // Primeiro lê a lista salva: para acrescentar é preciso saber o que já existe, e nos dois casos é ela que decide entre POST e PATCH.
    final respostaLeitura = await http.get(
      Uri.parse("$enderecoApi/tarefas"),
      headers: cabecalhos,
    );
    if (!mounted) return;
    if (respostaLeitura.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (respostaLeitura.statusCode != 200) {
      mostrarErroApi(context, respostaLeitura);
      return;
    }
    final List<dynamic> linhas = jsonDecode(respostaLeitura.body);
    final listaExisteNoServidor = linhas.isNotEmpty;

    // Substituir começa do zero; acrescentar parte da lista que já está salva (copiada, para não mexer na que veio do jsonDecode).
    final List<dynamic> valor = (substituir || !listaExisteNoServidor)
        ? []
        : List<dynamic>.from(linhas[0]["valor"]);

    for (final texto in tarefasSugeridas) {
      final textoLimpo = texto.trim();
      // O texto é a chave única da tarefa, então vazia ou repetida não entra (a mesma regra do incluirTarefa).
      if (textoLimpo.isNotEmpty &&
          !valor.any((t) => t["texto"] == textoLimpo)) {
        // As novas entram no fim das pendentes, antes das concluídas, como na tela.
        final posicao = valor.where((t) => t["concluded"] != true).length;
        valor.insert(posicao, {"texto": textoLimpo, "concluded": false});
      }
    }

    final http.Response respostaSalvar;
    if (listaExisteNoServidor) {
      respostaSalvar = await http.patch(
        Uri.parse("$enderecoApi/tarefas?email=eq.${widget.email}"),
        headers: cabecalhos,
        body: jsonEncode({"valor": valor}),
      );
    } else {
      respostaSalvar = await http.post(
        Uri.parse("$enderecoApi/tarefas"),
        headers: cabecalhos,
        body: jsonEncode({"email": widget.email, "valor": valor}),
      );
    }
    if (!mounted) return;
    if (respostaSalvar.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    // O POST devolve 201 e o PATCH devolve 204: qualquer 2xx é sucesso.
    if (respostaSalvar.statusCode >= 200 && respostaSalvar.statusCode < 300) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Lista de tarefas atualizada!")),
      );
      // Leva para a lista para a pessoa ver o resultado; a tela nova carrega as tarefas do servidor.
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) =>
              TelaTarefas(token: widget.token, email: widget.email),
        ),
      );
    } else {
      mostrarErroApi(context, respostaSalvar);
    }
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
      appBar: AppBar(title: const Text("Chat")),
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
  const TelaTarefas({super.key, required this.token, required this.email});
  final String token;
  final String email;
  @override
  State<TelaTarefas> createState() => _TelaTarefasState();
}

class _TelaTarefasState extends State<TelaTarefas> {
  final List<Tarefa> tarefas = [];
  final TextEditingController controlador = TextEditingController();
  // a chave é o texto da tarefa, para o desfazer cancelar o temporizador certo
  final Map<String, Timer> temporizadores = {};
  // Decide entre POST (criar a linha) e PATCH (alterar a linha). Começa false porque, se estiver errado, o POST dá 409 e o erro aparece; um PATCH sem linha daria 204 sem salvar nada.
  bool listaExisteNoServidor = false;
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
    final endereco = Uri.parse("$enderecoApi/tarefas");
    final response = await http.get(
      endereco,
      headers: {"Authorization": "Bearer ${widget.token}"},
    );
    if (!mounted) return;
    if (response.statusCode == 401) {
      voltarAoLogin(context);
      return;
    }
    if (response.statusCode == 200) {
      List<dynamic> responseBody = jsonDecode(response.body);
      // A resposta é uma lista de linhas da tabela; vazia quer dizer que a lista ainda não foi criada no servidor.
      if (responseBody.isNotEmpty) {
        List<dynamic> tarefasServidor = responseBody[0]["valor"];
        setState(() {
          for (final item in tarefasServidor) {
            Tarefa t = Tarefa(item["texto"]);
            t.concluded = item["concluded"];
            tarefas.add(t);
            // O AnimatedList nasceu vazio antes de a resposta chegar e só lê o initialItemCount uma vez; cada tarefa carregada precisa ser avisada.
            chaveLista.currentState!.insertItem(
              tarefas.length - 1,
              duration: duracaoAnimacoes,
            );
          }
          listaExisteNoServidor = true;
        });
      }
    }
  }

  Future<void> salvarTarefas() async {
    final listaDeTarefas = tarefas.map((t) => t.paraJson()).toList();
    if (!listaExisteNoServidor) {
      final endereco = Uri.parse("$enderecoApi/tarefas");
      final response = await http.post(
        endereco,
        body: jsonEncode({
          "email": widget.email.trim(),
          "valor": listaDeTarefas,
        }),
        headers: {
          "Content-Type": "application/json",
          "Authorization": "Bearer ${widget.token}",
        },
      );
      if (!mounted) return;
      if (response.statusCode == 401) {
        voltarAoLogin(context);
        return;
      }
      // Só marca depois da confirmação do servidor; se o POST falhar, o próximo salvamento tenta criar de novo.
      if (response.statusCode == 201) {
        listaExisteNoServidor = true;
      }
    } else {
      final endereco = Uri.parse(
        "$enderecoApi/tarefas?email=eq.${widget.email}",
      );
      final response = await http.patch(
        endereco,
        body: jsonEncode({"valor": listaDeTarefas}),
        headers: {
          "Content-Type": "application/json",
          "Authorization": "Bearer ${widget.token}",
        },
      );
      if (!mounted) return;
      if (response.statusCode == 401) {
        voltarAoLogin(context);
        return;
      }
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
      appBar: AppBar(
        title: Text('Lista de Tarefas | usuário: ${widget.email}'),
      ),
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
