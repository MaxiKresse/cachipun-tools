// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract Cachipun {

    
    // Tipos de datos
    

    
    enum Jugada { NINGUNA, PIEDRA, PAPEL, TIJERA }

    // Estados del juego
    enum Estado { ESPERANDO_JUGADORES, ESPERANDO_REVEAL, FINALIZADO }

    // Datos de cada jugador
    struct Jugador {
        address payable addr;
        bytes32 commitHash;   // hash(jugada + secreto) — no revela la jugada
        Jugada jugada;        // se llena solo al revelar
        bool haCommiteado;
        bool haRevelado;
    }

    
    // Variables estado
    
    Jugador public jugador1;
    Jugador public jugador2;
    Estado public estado;
    uint256 public apuesta;
    uint256 public tiempoLimiteReveal;
    uint256 public constant TIEMPO_REVEAL = 5 minutes;


    
    // Eventos (quedan registrados en blockchain)
    
    event JugadaCommiteada(address jugador);
    event JugadaRevelada(address jugador, Jugada jugada);
    event GanadorDeterminado(address ganador, uint256 premio);
    event EmpateApuestaDevuelta(uint256 monto);
    event ApuestaAnulada(string razon);

    
    // Mdificadores

    modifier soloJugadores() {
        require(
            msg.sender == jugador1.addr || msg.sender == jugador2.addr,
            "No eres un jugador registrado"
        );
        _;
    }

    modifier enEstado(Estado _estado) {
        require(estado == _estado, "Accion no permitida en este estado");
        _;
    }

    
    // Fase 1: COMMIT (apostar con jugada secreta)
    

    function commit(bytes32 _hash) external payable enEstado(Estado.ESPERANDO_JUGADORES) {
        require(msg.value > 0, "Debes apostar algo de ETH");

        if (jugador1.addr == address(0)) {
            // Registro jugador 1
            jugador1.addr = payable(msg.sender);
            jugador1.commitHash = _hash;
            jugador1.haCommiteado = true;
            apuesta = msg.value;
            emit JugadaCommiteada(msg.sender);
        } else {
            // Registro jugador 2
            require(msg.sender != jugador1.addr, "Ya eres el jugador 1");
            require(msg.value == apuesta, "Debes apostar la misma cantidad que el jugador 1");
            jugador2.addr = payable(msg.sender);
            jugador2.commitHash = _hash;
            jugador2.haCommiteado = true;
            // Iniciar cuenta regresiva para revelar
            estado = Estado.ESPERANDO_REVEAL;
            tiempoLimiteReveal = block.timestamp + TIEMPO_REVEAL;
            emit JugadaCommiteada(msg.sender);
        }
    }

    
    // fase 2: REVElAR (revelar jugada real)
    

    function reveal(Jugada _jugada, uint256 _secreto) external soloJugadores enEstado(Estado.ESPERANDO_REVEAL) {
        require(block.timestamp <= tiempoLimiteReveal, "Tiempo de reveal expirado");
        require(_jugada != Jugada.NINGUNA, "Jugada invalida");

        // Reconstruir el hash y comparar con el commit original
        bytes32 hashCalculado = keccak256(abi.encodePacked(_jugada, _secreto));

        if (msg.sender == jugador1.addr) {
            require(!jugador1.haRevelado, "Ya revelaste tu jugada");
            require(hashCalculado == jugador1.commitHash, "Hash incorrecto - posible trampa");
            jugador1.jugada = _jugada;
            jugador1.haRevelado = true;
            emit JugadaRevelada(msg.sender, _jugada);
        } else {
            require(!jugador2.haRevelado, "Ya revelaste tu jugada");
            require(hashCalculado == jugador2.commitHash, "Hash incorrecto - posible trampa");
            jugador2.jugada = _jugada;
            jugador2.haRevelado = true;
            emit JugadaRevelada(msg.sender, _jugada);
        }

        // Si ambos revelaron -> determinar ganador
        if (jugador1.haRevelado && jugador2.haRevelado) {
            _determinarGanador();
        }
    }

    
    // fase 3 determinar que jugador gana (interna)
    

    function _determinarGanador() internal {
        estado = Estado.FINALIZADO;
        uint256 premio = address(this).balance;

        Jugada j1 = jugador1.jugada;
        Jugada j2 = jugador2.jugada;

        if (j1 == j2) {
            // Empate: devolver apuestas
            jugador1.addr.transfer(apuesta);
            jugador2.addr.transfer(apuesta);
            emit EmpateApuestaDevuelta(apuesta);
        } else if (
            (j1 == Jugada.PIEDRA  && j2 == Jugada.TIJERA) ||
            (j1 == Jugada.PAPEL   && j2 == Jugada.PIEDRA) ||
            (j1 == Jugada.TIJERA  && j2 == Jugada.PAPEL)
        ) {
            jugador1.addr.transfer(premio);
            emit GanadorDeterminado(jugador1.addr, premio);
        } else {
            jugador2.addr.transfer(premio);
            emit GanadorDeterminado(jugador2.addr, premio);
        }
    }

    
    // CASO ESPECIAL: alguien no reveló a tiempo
    

    function reclamarVictoriaPorTiempo() external soloJugadores enEstado(Estado.ESPERANDO_REVEAL) {
        require(block.timestamp > tiempoLimiteReveal, "El tiempo aun no expira");

        estado = Estado.FINALIZADO;
        uint256 premio = address(this).balance;

        if (jugador1.haRevelado && !jugador2.haRevelado) {
            // J1 reveló, J2 no → gana J1
            jugador1.addr.transfer(premio);
            emit GanadorDeterminado(jugador1.addr, premio);
        } else if (!jugador1.haRevelado && jugador2.haRevelado) {
            // J2 reveló, J1 no → gana J2
            jugador2.addr.transfer(premio);
            emit GanadorDeterminado(jugador2.addr, premio);
        } else {
            // Ninguno reveló → devolver apuestas
            jugador1.addr.transfer(apuesta);
            jugador2.addr.transfer(apuesta);
            emit ApuestaAnulada("Ninguno revelo a tiempo");
        }
    }

    
    // Funciones Auxliares
    

    // Genera el hash ANTES de hacer commit 
    function generarHash(Jugada _jugada, uint256 _secreto) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(_jugada, _secreto));
    }

    // Ver cuánto ETH tiene el contrato ahora mismo
    function verBalance() external view returns (uint256) {
        return address(this).balance;
    }

    // Reiniciar juego (solo si ya terminó)
    function resetearJuego() external enEstado(Estado.FINALIZADO) soloJugadores {
        delete jugador1;
        delete jugador2;
        estado = Estado.ESPERANDO_JUGADORES;
        apuesta = 0;
        tiempoLimiteReveal = 0;
    }
}
