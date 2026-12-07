<?php
// Local editor CLI only; do not deploy to web root.
if (PHP_SAPI !== 'cli') { http_response_code(403); exit; }
function stop($m) { throw new RuntimeException($m); }
function read_items($api) {
    $data = json_decode(file_get_contents($api.'/items.json'), true, 512, JSON_THROW_ON_ERROR);
    if (!is_array($data['items'] ?? null)) stop('Invalid items.json');
    return $data;
}
function price_of($v) { return is_array($v) ? ($v['price'] ?? null) : $v; }
function replace_file($path, $content) {
    $tmp = tempnam(dirname($path), '.hvm_');
    if ($tmp === false) stop('Cannot create temporary file');
    try {
        if (file_put_contents($tmp, $content) !== strlen($content)) stop('Cannot write temporary file');
        if (!rename($tmp, $path)) stop('Cannot replace '.$path);
    } finally { if (is_file($tmp)) unlink($tmp); }
}
try {
    $mode = $argv[1] ?? ''; $api = realpath($argv[2] ?? ''); $shop = $argv[3] ?? '';
    $files = ['jeff'=>'jeff_shop_catalog.php','premium'=>'premium_catalog.php'];
     $event = preg_match('/\Aevent:([a-zA-Z0-9_-]{1,48})\z/', $shop, $match) === 1;
    if ($event) $files[$shop] = 'events/'.$match[1].'.json';
    if (!$api || !isset($files[$shop]) || !in_array($mode,['read','save'],true)) stop('Invalid arguments');
    $path = $api.'/'.$files[$shop];
    if (!is_file($path)) stop('Catalog not found: '.$path);
    $lock = fopen($path.'.hvm.lock','c');
    if (!$lock || !flock($lock, LOCK_EX)) stop('Cannot lock catalog');
    $hash = hash_file('sha256',$path);
    $eventData = $event ? json_decode(file_get_contents($path),true,512,JSON_THROW_ON_ERROR) : null;
    $old = $event ? ($eventData['shop']??null) : require $path;
    if (!is_array($old)) stop('Invalid PHP catalog');
    $items = read_items($api);
    $prices = []; $limits = [];
    foreach ($old as $id=>$offer) {
        $p = price_of($offer);
        if (!is_int($p) || $p <= 0 || ($shop==='jeff' && is_array($offer))) stop('Unsupported offer: '.$id);
        $prices[$id]=$p;
        if ($event) $limits[$id]=(int)($offer['limit']??0);
    }
    if ($mode==='read') { echo json_encode(['ok'=>true,'hash'=>$hash,'prices'=>(object)$prices,'limits'=>(object)$limits,'items'=>(object)$items['items'],'crops'=>(object)($items['crops']??[])],JSON_THROW_ON_ERROR); exit; }
    $request = json_decode(file_get_contents($argv[4]),true,512,JSON_THROW_ON_ERROR);
    if (($request['hash']??'') !== $hash) stop('Catalog changed on disk; reload first');
    if (!is_array($request['prices']??null)) stop('Invalid price list');
    $next=[];
     $ordered=$request['order']??array_keys($request['prices']);
    if (!is_array($ordered) || count($ordered)!==count($request['prices']) || count(array_unique($ordered))!==count($ordered)) stop('Invalid order');
    foreach ($ordered as $id) {
        $p=$request['prices'][$id]??null;
        if (!isset($items['items'][$id])) stop('Item not exported: '.$id);
        if (!is_int($p) || $p<1 || $p>10000000) stop('Invalid price: '.$id);
        if ($shop==='jeff' && ($items['items'][$id]['type']??'')==='seed' && empty($items['crops'][$id]['seasons'])) stop('Seed has no seasons: '.$id);
        $offer=$old[$id]??null;
        if ($event) { $limit=$request['limits'][$id]??0; if (!is_int($limit)||$limit<0||$limit>1000000) stop('Invalid event limit'); $offer=is_array($offer)?$offer:[]; $offer['price']=$p; $offer['limit']=$limit; $next[$id]=$offer; } elseif (is_array($offer)) { $offer['price']=$p; $next[$id]=$offer; } else { $next[$id]=$p; }
    }
    $project=realpath($argv[5]??'');
    if (!$project || !is_file($project.'/project.godot')) stop('Invalid Godot project');
    $backup=dirname($project).'/_HVM_PATCH_BACKUPS/SHOP_MANAGER_'.date('Ymd_His').'_'.bin2hex(random_bytes(4));
    if (!mkdir($backup,0777,true)) stop('Cannot create backup');
    if (!copy($path,$backup.'/'.basename($files[$shop]))) stop('Cannot backup catalog');
    $mirror=$project.'/scripts/UI/jeff_preview_catalog.json';
    $mirrorExisted=is_file($mirror);
    if ($shop==='jeff' && $mirrorExisted && !copy($mirror,$backup.'/jeff_preview_catalog.json')) stop('Cannot backup preview');
    $code="<?php\n// Managed by HVM Shop Manager\nreturn ".var_export($next,true).";\n";
    if ($event) { $eventData['shop']=(object)$next; $code=json_encode($eventData,JSON_PRETTY_PRINT|JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR)."\n"; }
    replace_file($path,$code);
    try {
        if ($shop==='jeff') replace_file($mirror,json_encode((object)$next,JSON_PRETTY_PRINT|JSON_THROW_ON_ERROR)."\n");
    } catch(Throwable $e) { replace_file($path,file_get_contents($backup.'/'.basename($files[$shop]))); throw $e; }
    echo json_encode(['ok'=>true,'backup'=>$backup,'hash'=>hash_file('sha256',$path)],JSON_THROW_ON_ERROR);
} catch(Throwable $e) { echo json_encode(['ok'=>false,'error'=>$e->getMessage()],JSON_INVALID_UTF8_SUBSTITUTE); exit(1); }
