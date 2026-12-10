Old Fool's IDE — Integracao Roblox Studio (Arch Linux + Rojo)
=============================================================

1. Instale o Rojo no Arch Linux (escolha 1 opcao):
   - Via AUR (mais rapido):
       yay -S rojo-bin
   - Ou via Rokit:
       yay -S rokit-bin && rokit add rojo-rbx/rojo && rokit install

2. Instale o plugin Rojo 7 no Roblox Studio (via Vinegar):
   - No Roblox Studio, abra a Toolbox / Creator Store e instale "Rojo 7".
   - Ou baixe o arquivo Rojo.rbxm da release no GitHub do Rojo e coloque na
     pasta de Plugins do Studio (no Studio: aba Plugins -> Plugins Folder).

3. Rode a IDE:
       love OldFoolsIDE

4. Atalhos na IDE:
   - F6         : Escolher ou criar pasta de projeto Roblox (cria default.project.json + src/ e liga o Rojo)
   - F5         : Salvar tudo e sincronizar/iniciar Rojo em modo .luau (ou rodar LÖVE/Kotlin nos outros modos)
   - Shift + F5 : Parar o servidor Rojo
   - Ctrl + S   : Salvar arquivo (o Rojo envia instantaneamente para o Roblox Studio)
   - F3         : Ver logs do Rojo no Terminal interno
   - F4         : Alternar modo de sintaxe (LUA / LUAU / KOTLIN)
