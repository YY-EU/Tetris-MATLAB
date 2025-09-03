function tetris()
% TETRIS.M — Classic Tetris in pure MATLAB (single file)
% Fixed version (handles deleted text objects causing "Invalid or deleted object")
% Controls:
%   A / LeftArrow   = move left
%   D / RightArrow  = move right
%   S / DownArrow   = soft drop
%   W / UpArrow     = rotate clockwise
%   Space           = hard drop
%   P               = pause / resume
%   R               = restart
%   Q / Esc         = quit
% Save this file as tetris_fixed.m and run `tetris_fixed` in MATLAB.

%% --- Config ---
cfg.W = 10;                 % board width
cfg.H = 20;                 % board height
cfg.cell = 28;              % pixel size per cell (for drawing)
cfg.border = 2;             % inner padding in each cell
cfg.linesPerLevel = 10;     % lines required to level up
cfg.softDropScore = 1;      % per cell
cfg.hardDropScore = 2;      % per cell
cfg.initGravity = 0.8;      % seconds per row at level 1
cfg.levelFactor = 0.85;     % gravity multiplier per level (smaller = faster)
cfg.lockDelay = 0.35;       % seconds you can still shift/rotate on ground
cfg.previewCount = 3;       % pieces shown in NEXT box
cfg.useHold = true;         % enable HOLD feature
rng('shuffle');

%% --- Colors (RGB) ---
COL.bg         = [0.07 0.07 0.09];
COL.grid       = [0.12 0.12 0.15];
COL.wall       = [0.25 0.25 0.28];
COL.text       = [0.95 0.95 0.98];

% Piece colors (I, O, T, S, Z, J, L)
COL.piece = [...
    0.00 0.80 0.80;  % I
    0.95 0.85 0.10;  % O
    0.60 0.30 0.80;  % T
    0.15 0.75 0.25;  % S
    0.90 0.20 0.25;  % Z
    0.20 0.45 0.90;  % J
    0.95 0.55 0.15]; % L

%% --- Shapes (each rotation is a list of [x y] tiles, pivot-centered) ---
S = defineShapes();

%% --- UI Setup ---
pad = 12;
sideW = 7; % side panel width in cells
figW = cfg.W + sideW;
figH = cfg.H;

fig = figure('Name','TETRIS (MATLAB)', ...
    'NumberTitle','off', 'Color', COL.bg, ...
    'MenuBar','none','ToolBar','none', ...
    'KeyPressFcn', @onKey, ...
    'CloseRequestFcn', @onClose, ...
    'Units','pixels', ...
    'Position', centerFig(figW*cfg.cell+2*pad, figH*cfg.cell+2*pad));

ax = axes('Parent',fig, 'Units','pixels', ...
    'Position',[pad pad figW*cfg.cell figH*cfg.cell], ...
    'XLim',[0 figW], 'YLim',[0 figH], 'YDir','reverse', ...
    'Visible','off');
hold(ax,'on');

% draw static grid once (we'll redraw inside render after clearing)
drawGrid(ax, cfg, COL);

% Side panels
nextAx = axes('Parent',fig,'Units','pixels', ...
    'Position',[pad + cfg.W*cfg.cell + 10, pad+cfg.cell*2, ...
                sideW*cfg.cell-20, cfg.cell*10], ...
    'XLim',[0,sideW], 'YLim',[0,10], 'YDir','reverse', 'Visible','off');
hold(nextAx,'on'); rectangle(nextAx,'Position',[0 0 sideW 10], 'FaceColor',COL.grid, 'EdgeColor','none');

holdAx = axes('Parent',fig,'Units','pixels', ...
    'Position',[pad + cfg.W*cfg.cell + 10, pad+cfg.cell*13, ...
                sideW*cfg.cell-20, cfg.cell*4], ...
    'XLim',[0,sideW], 'YLim',[0,4], 'YDir','reverse', 'Visible','off');
hold(holdAx,'on'); rectangle(holdAx,'Position',[0 0 sideW 4], 'FaceColor',COL.grid, 'EdgeColor','none');

%% --- Game State ---
G = [];
resetGame();

%% --- Main Loop ---
lastFall = tic;            % time since last gravity drop
lockTimer = [];            % timer for lock delay (when touching ground)
fallInterval = gravityForLevel(G.level);
needSpawn = true;          % spawn at loop start
isPaused = false;
justHardDropped = false;

while isvalid(fig)
    if isPaused
        drawnow; pause(0.02);
        continue;
    end

    if needSpawn
        if ~spawnPiece()
            G.gameOver = true;
        end
        needSpawn = false;
        fallInterval = gravityForLevel(G.level);
        lastFall = tic;
        lockTimer = [];
        justHardDropped = false;
    end

    % Auto fall based on gravity
    if toc(lastFall) >= fallInterval
        if ~tryMove(0,1,0) % try to move down
            % touching ground — start/continue lock delay
            if isempty(lockTimer), lockTimer = tic; end
            if toc(lockTimer) >= cfg.lockDelay || justHardDropped
                lockPiece();
                cleared = clearLines();
                updateScoreOnClear(cleared);
                needSpawn = true;
            end
        else
            lastFall = tic; % reset fall timer if moved
            lockTimer = [];
        end
    end

    % Draw
    render();

    drawnow limitrate;
    pause(0.01);

    if G.gameOver
        render(); % draw once to show Game Over overlay
        drawnow;
        uiwait(msgbox("Game Over! Press R to restart, or Q to quit.", 'Tetris','modal'));
        isPaused = true; % pause until player acts
        G.awaitingAction = true;
    end
end

%% --- Nested: event handlers and helpers -------------------------------

    function onKey(~,evt)
        if ~isvalid(fig), return; end
        key = lower(evt.Key);

        % Allow quit anytime
        if any(strcmp(key, {'escape','q'})), delete(fig); return; end

        % Pause toggle
        if strcmp(key,'p')
            isPaused = ~isPaused;
            return;
        end

        % Restart
        if strcmp(key,'r')
            resetGame();
            isPaused = false;
            return;
        end

        if isPaused, return; end

        % HOLD (once per spawn)
        if cfg.useHold && strcmp(key,'c')
            doHold();
            return;
        end

        % Movement / rotation
        moved = false;
        rotated = false;
        switch key
            case {'leftarrow','a'}
                moved = tryMove(-1,0,0);
            case {'rightarrow','d'}
                moved = tryMove(1,0,0);
            case {'downarrow','s'}
                moved = tryMove(0,1,0);
                if moved, G.score = G.score + cfg.softDropScore; end
            case {'uparrow','w'}
                rotated = tryMove(0,0,1); % rotate CW
            case {'space'}
                % Hard drop
                dist = 0;
                while tryMove(0,1,0)
                    dist = dist + 1;
                end
                if dist>0
                    G.score = G.score + dist*cfg.hardDropScore;
                end
                justHardDropped = true;
            otherwise
                % ignore
        end

        % Ground touch resets
        if moved || rotated
            % if moved up from ground, reset lock timer
            lockTimer = [];
        end
    end

    function onClose(~,~)
        try, delete(fig); catch, end %#ok<TRYNC>
    end

    function resetGame()
        G.board = zeros(cfg.H, cfg.W);    % 0 empty, else 1..7 for pieces
        G.score = 0;
        G.level = 1;
        G.lines = 0;
        G.hold = 0;            % 0 = empty
        G.holdLocked = false;  % cannot hold twice in a row
        G.gameOver = false;
        G.awaitingAction = false;
        G.bag = shuffleBag();
        G.nextQueue = getNextQueue(cfg.previewCount);
        G.piece = []; % current piece struct
        needSpawn = true;
        isPaused = false;
    end

    function fall = gravityForLevel(level)
        fall = cfg.initGravity * (cfg.levelFactor)^(max(level-1,0));
        fall = max(0.05, fall); % clamp to avoid too fast
    end

    function bag = shuffleBag()
        bag = randperm(7); % 1..7
    end

    function nq = getNextQueue(k)
        % Fill from bag ensuring at least k upcoming
        while numel(G.bag) < k
            G.bag = [G.bag, shuffleBag()]; %#ok<AGROW>
        end
        nq = G.bag(1:k);
        G.bag(1:k) = [];
    end

    function ok = spawnPiece()
        % Pop 1 from nextQueue; then refill tail from bag
        if isempty(G.nextQueue)
            G.nextQueue = getNextQueue(cfg.previewCount);
        end
        tID = G.nextQueue(1);
        G.nextQueue = [G.nextQueue(2:end), getNextQueue(1)];
        G.piece.id = tID;
        G.piece.rot = 1;
        G.piece.xy  = [floor(cfg.W/2)-1, 0]; % spawn near top (x,y)
        G.holdLocked = false;
        justHardDropped = false;

        % If spawn blocked -> game over
        ok = isValidPos(G.piece.id, G.piece.rot, G.piece.xy);
    end

    function ok = tryMove(dx, dy, drot)
        if isempty(G.piece), ok=false; return; end
        new = G.piece;
        new.xy = new.xy + [dx, dy];
        new.rot = wrapRot(new.rot + drot);
        % Simple wall kicks: try a few offsets if rotation collides
        kicks = [0 0; -1 0; 1 0; -2 0; 2 0; 0 -1];
        if drot~=0
            ok=false;
            for k = 1:size(kicks,1)
                test = new; test.xy = new.xy + kicks(k,:);
                if isValidPos(test.id, test.rot, test.xy)
                    G.piece = test; ok=true; return;
                end
            end
            return
        else
            ok = isValidPos(new.id, new.rot, new.xy);
            if ok, G.piece = new; end
        end
    end

    function r = wrapRot(r)
        r = mod(r-1,4)+1; % 1..4
    end

    function tf = isValidPos(id, rot, xy)
        [pts, ~] = pieceTiles(id, rot);
        X = pts(:,1) + xy(1);
        Y = pts(:,2) + xy(2);
        % bounds
        if any(X<0 | X>=cfg.W | Y<0 | Y>=cfg.H)
            % allow Y<0 only for spawn region (invisible)
            if any(Y<0) && ~any(Y>=0) % entirely above is OK
                % still okay if not colliding with placed blocks
                tf = ~any(arrayfun(@(x,y) (y>=0 && G.board(y+1,x+1)~=0), X, Y));
                return;
            end
            tf = false; return;
        end
        % collision on board
        idx = sub2ind(size(G.board), Y+1, X+1);
        tf = all(G.board(idx)==0);
    end

    function lockPiece()
        [pts, id] = pieceTiles(G.piece.id, G.piece.rot);
        X = pts(:,1) + G.piece.xy(1);
        Y = pts(:,2) + G.piece.xy(2);
        valid = (Y>=0 & Y<cfg.H & X>=0 & X<cfg.W);
        inds = sub2ind(size(G.board), Y(valid)+1, X(valid)+1);
        G.board(inds) = id;
        G.piece = [];
    end

    function nCleared = clearLines()
        rows = find(all(G.board~=0,2)); % full rows
        nCleared = numel(rows);
        if nCleared==0, return; end
        % Remove and shift
        G.board(rows,:) = [];
        G.board = [zeros(nCleared, cfg.W); G.board];
    end

    function updateScoreOnClear(n)
        if n<=0, return; end
        % Classic scoring
        add = [0 100 300 500 800]; % per 1..4 lines
        G.score = G.score + add(n+1) * G.level;
        G.lines = G.lines + n;
        % Level up
        if floor(G.lines/cfg.linesPerLevel)+1 > G.level
            G.level = G.level + 1;
        end
    end

    function doHold()
        if G.holdLocked, return; end
        cur = G.piece.id;
        if G.hold==0
            G.hold = cur;
            % spawn new right away
            needSpawn = ~spawnPiece();
        else
            G.piece.id = G.hold; G.piece.rot = 1; G.piece.xy = [floor(cfg.W/2)-1, 0];
            G.hold = cur;
            if ~isValidPos(G.piece.id, G.piece.rot, G.piece.xy)
                G.gameOver = true;
            end
        end
        G.holdLocked = true;
    end

    function render()
        % Clear axis but we recreate the title & text handles each frame
        cla(ax);
        drawGrid(ax, cfg, COL); % redraw grid lines/background

        % Placed blocks
        for y=0:cfg.H-1
            for x=0:cfg.W-1
                id = G.board(y+1,x+1);
                if id~=0
                    drawCell(ax, x, y, COL.piece(id,:), cfg, COL);
                end
            end
        end

        % Ghost + current piece
        if ~isempty(G.piece)
            % Ghost
            ghost = G.piece;
            while isValidPos(ghost.id, ghost.rot, ghost.xy + [0 1])
                ghost.xy = ghost.xy + [0 1];
            end
            [ptsG, ~] = pieceTiles(ghost.id, ghost.rot);
            for i=1:size(ptsG,1)
                gx = ptsG(i,1)+ghost.xy(1); gy = ptsG(i,2)+ghost.xy(2);
                if gy>=0
                    patch(ax,[gx gx+1 gx+1 gx],[gy gy gy+1 gy+1],COL.text, ...
                        'FaceAlpha',0.08, 'EdgeColor','none');
                end
            end

            % Current
            [pts, id] = pieceTiles(G.piece.id, G.piece.rot);
            for i=1:size(pts,1)
                cx = pts(i,1)+G.piece.xy(1); cy = pts(i,2)+G.piece.xy(2);
                if cy>=0
                    drawCell(ax, cx, cy, COL.piece(id,:), cfg, COL);
                end
            end
        end

        % Side info (recreate text handles each frame to avoid invalid handles)
        text(ax, cfg.W+0.7, 3, sprintf('Score: %d', G.score), 'Color',COL.text, 'FontSize',12, 'FontName','Consolas');
        text(ax, cfg.W+0.7, 2.3, sprintf('Lines: %d', G.lines), 'Color',COL.text, 'FontSize',12, 'FontName','Consolas');
        text(ax, cfg.W+0.7, 1.6, sprintf('Level: %d', G.level), 'Color',COL.text, 'FontSize',12, 'FontName','Consolas');
        title(ax, 'TETRIS', 'Color', COL.text, 'FontSize',18, 'FontWeight','bold');

        % NEXT preview
        cla(nextAx);
        rectangle(nextAx,'Position',[0 0 sideW 10],'FaceColor',COL.grid,'EdgeColor','none');
        for k=1:min(cfg.previewCount, numel(G.nextQueue))
            id = G.nextQueue(k);
            drawMiniPiece(nextAx, S{id}{1}, id, (k-1)*3.2+1.2, 1.2, COL, cfg);
        end

        % HOLD preview
        cla(holdAx);
        rectangle(holdAx,'Position',[0 0 sideW 4],'FaceColor',COL.grid,'EdgeColor','none');
        if G.hold~=0
            drawMiniPiece(holdAx, S{G.hold}{1}, G.hold, 1.2, 0.7, COL, cfg);
        end

        % Borders
        plot(ax,[0 0 cfg.W cfg.W 0],[0 cfg.H cfg.H 0 0],'Color',COL.wall,'LineWidth',2);

        % Overlay
        if G.gameOver
            rectangle(ax,'Position',[0 0 cfg.W cfg.H],'FaceColor',[0 0 0],'FaceAlpha',0.5,'EdgeColor','none');
            text(ax,cfg.W/2,cfg.H/2,'GAME OVER','Color',COL.text,'HorizontalAlignment','center',...
                'FontSize',20,'FontWeight','bold');
            text(ax,cfg.W/2,cfg.H/2+2,'R = Restart,  Q = Quit','Color',COL.text*0.9,...
                'HorizontalAlignment','center','FontSize',12);
        elseif isPaused
            rectangle(ax,'Position',[0 0 cfg.W cfg.H],'FaceColor',[0 0 0],'FaceAlpha',0.35,'EdgeColor','none');
            text(ax,cfg.W/2,cfg.H/2,'PAUSED','Color',COL.text,'HorizontalAlignment','center',...
                'FontSize',20,'FontWeight','bold');
        end
    end

%% --- Shape helpers & drawing -----------------------------------------

    function S = defineShapes()
        % 7 tetrominoes; each with 4 rotations (as sets of [x y] tiles)
        % Coordinates are chosen so shapes rotate in a small box
        I = { [0 1; 1 1; 2 1; 3 1], ...
              [2 0; 2 1; 2 2; 2 3], ...
              [0 2; 1 2; 2 2; 3 2], ...
              [1 0; 1 1; 1 2; 1 3] };

        O = { [1 1; 2 1; 1 2; 2 2], ...
              [1 1; 2 1; 1 2; 2 2], ...
              [1 1; 2 1; 1 2; 2 2], ...
              [1 1; 2 1; 1 2; 2 2] };

        T = { [1 1; 0 1; 2 1; 1 2], ...
              [1 1; 1 0; 1 2; 2 1], ...
              [0 1; 1 1; 2 1; 1 0], ...
              [1 1; 1 0; 1 2; 0 1] };

        S_ = { [1 1; 2 1; 0 2; 1 2], ...
               [1 0; 1 1; 2 1; 2 2], ...
               [1 1; 2 1; 0 2; 1 2], ...
               [1 0; 1 1; 2 1; 2 2] };

        Z = { [0 1; 1 1; 1 2; 2 2], ...
              [2 0; 2 1; 1 1; 1 2], ...
              [0 1; 1 1; 1 2; 2 2], ...
              [2 0; 2 1; 1 1; 1 2] };

        J = { [0 1; 0 2; 1 2; 2 2], ...
              [1 0; 2 0; 1 1; 1 2], ...
              [0 1; 1 1; 2 1; 2 0], ...
              [1 0; 1 1; 0 2; 1 2] };

        L = { [2 1; 0 2; 1 2; 2 2], ...
              [1 0; 1 1; 1 2; 2 2], ...
              [0 1; 1 1; 2 1; 0 0], ...
              [0 0; 1 0; 1 1; 1 2] };

        S = {I,O,T,S_,Z,J,L};
        % Shift all shapes so minimal x,y = 0 (nicer preview rendering)
        for i=1:numel(S)
            for r=1:4
                pts = S{i}{r};
                pts(:,1) = pts(:,1) - min(pts(:,1));
                pts(:,2) = pts(:,2) - min(pts(:,2));
                S{i}{r} = pts;
            end
        end
    end

    function [pts, id] = pieceTiles(id, rot)
        pts = S{id}{rot}; % (n x 2) [x y]
    end

    function drawCell(axh, x, y, color, cfg, COL)
        % outer
        rectangle(axh,'Position',[x y 1 1], 'FaceColor',color, 'EdgeColor','none');
        % inner bevel
        b = cfg.border/cfg.cell;
        rectangle(axh,'Position',[x+b y+b 1-2*b 1-2*b], 'FaceColor',color*0.7+0.3, 'EdgeColor',[0 0 0 0.15]);
    end

    function drawMiniPiece(axh, pts, id, offx, offy, COL, cfg)
        % Draw in a small box
        for i=1:size(pts,1)
            x = offx + pts(i,1)*0.45;
            y = offy + pts(i,2)*0.45;
            rectangle(axh,'Position',[x y 0.42 0.42], 'FaceColor',COL.piece(id,:), 'EdgeColor','none');
            rectangle(axh,'Position',[x+0.05 y+0.05 0.32 0.32], 'FaceColor',COL.piece(id,:)*0.7+0.3, 'EdgeColor',[0 0 0 0.15]);
        end
    end

    function drawGrid(axh, cfg, COL)
        % background for side panel area
        rectangle(axh,'Position',[cfg.W 0 7 cfg.H], 'FaceColor',COL.bg, 'EdgeColor','none');
        % subtle grid lines on board
        for x=0:cfg.W
            plot(axh,[x x],[0 cfg.H],'Color',[0 0 0 0.1],'LineWidth',0.5);
        end
        for y=0:cfg.H
            plot(axh,[0 cfg.W],[y y],'Color',[0 0 0 0.1],'LineWidth',0.5);
        end
    end

    function pos = centerFig(w,h)
        old = get(0,'ScreenSize');
        pos = [ (old(3)-w)/2, (old(4)-h)/2, w, h ];
    end

end
