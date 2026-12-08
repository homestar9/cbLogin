<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;

// One full, literal tone class per message type. Never build the tone suffix from a
// variable: PurgeCSS only keeps a class whose whole name appears in the template, so
// a composed one would lose its styles. The build fails if you try.
switch( args.msgStruct.type ){
    case "warn" : {
        local.toneClass = "#p#-alert--warning";
        break;
    }
    case "error" : {
        local.toneClass = "#p#-alert--danger";
        break;
    }
    case "success" : {
        local.toneClass = "#p#-alert--success";
        break;
    }
    // cbMessageBox's dark and light types have no colour meaning; the kit's neutral tone fits.
    case "dark" :
    case "light" : {
        local.toneClass = "#p#-alert--neutral";
        break;
    }
    // info, and anything unknown: the kit's default tone, stated explicitly.
    default : {
        local.toneClass = "#p#-alert--info";
    }
}
</cfscript>
<cfoutput>
<div class="#p#-alert #local.toneClass#" role="alert">
    <div class="#p#-alert__body">
        <div class="#p#-alert__text">#args.msgStruct.message#</div>
    </div>
</div>
</cfoutput>
