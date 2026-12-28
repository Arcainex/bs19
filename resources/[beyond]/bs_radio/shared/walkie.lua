Walkie = {
    directRange = 450.0, portableLife = 3600, portableRange = 900.0,
    -- Direct-link quality tunables: ratio is distance divided by the pair's direct range.
    degrade = { fair = 0.60, poor = 0.85, dropoutFrom = 0.90, dropoutMax = 0.40 },
    tiers = {
        {item='radio',label='Field radio',hops=2,effect=1,range=300.0},
        {item='radio_advanced',label='Expedition radio',hops=4,effect=2,range=700.0},
        {item='radio_military',label='Military radio',hops=999,effect=3,range=1500.0}
    },
    antennas = {
        {id='sandy',label='Sandy Shores relay',x=1692.7,y=2533.5,z=60.5,range=4500.0,linkRange=9000.0,enabled=true},
        {id='chiliad',label='Mount Chiliad relay',x=451.0,y=5566.0,z=794.0,range=6500.0,linkRange=14000.0,enabled=true},
        {id='city',label='Los Santos relay',x=735.7,y=132.4,z=80.7,range=4500.0,linkRange=9000.0,enabled=true}
    }
}
WalkieGraph = {}
function WalkieGraph.distance(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end
-- Effect ids sent to bs_voice, cleanest first: one degradation step moves one slot right.
WalkieGraph.ladder = {3,2,1,4,5}
function WalkieGraph.tierRange(index)
    local entry=Walkie.tiers[index]
    if entry and type(entry.range)=='number' and entry.range>0 then return entry.range end
    return Walkie.directRange
end
-- A transmitter/receiver pair uses the shorter of the two tiers' direct ranges.
function WalkieGraph.pairRange(a,b) return math.min(WalkieGraph.tierRange(a),WalkieGraph.tierRange(b)) end
function WalkieGraph.ratio(distance,range)
    if not range or range<=0 then return 0 end
    return distance/range
end
function WalkieGraph.steps(ratio)
    local d=Walkie.degrade
    if ratio>=d.poor then return 2 end
    if ratio>=d.fair then return 1 end
    return 0
end
function WalkieGraph.baseEffect(index)
    local entry=Walkie.tiers[index]
    return (entry and entry.effect) or index
end
-- Effect id for a direct link: baseEffect moved down the ladder by the distance ratio.
function WalkieGraph.quality(distance,range,baseEffect)
    local ladder=WalkieGraph.ladder
    local pos
    for i,effect in ipairs(ladder) do if effect==baseEffect then pos=i break end end
    if not pos then return baseEffect end
    return ladder[math.min(#ladder,pos+WalkieGraph.steps(WalkieGraph.ratio(distance,range)))]
end
-- Probability of skipping this tick's audio for a direct link at the given ratio.
function WalkieGraph.dropout(ratio)
    local d=Walkie.degrade
    if ratio<d.dropoutFrom then return 0 end
    return math.min(1,(ratio-d.dropoutFrom)/(1-d.dropoutFrom)*d.dropoutMax)
end
function WalkieGraph.connected(a,b,nodes,hops,bucket,direct)
    if WalkieGraph.distance(a,b)<=(direct or Walkie.directRange) then return true end
    local queue, seen = {}, {}
    for i,node in ipairs(nodes) do
        if node.enabled and (not node.bucket or node.bucket==bucket) and not node.disrupted and WalkieGraph.distance(a,node)<=node.range then queue[#queue+1]={i,0};seen[i]=true end
    end
    local head=1
    while head<=#queue do
        local entry=queue[head];head=head+1
        local node=nodes[entry[1]]
        if WalkieGraph.distance(b,node)<=node.range then return true end
        if entry[2]<hops then
            for i,nextNode in ipairs(nodes) do
                if not seen[i] and nextNode.enabled and not nextNode.disrupted and (not nextNode.bucket or nextNode.bucket==bucket) and WalkieGraph.distance(node,nextNode)<=math.min(node.linkRange,nextNode.linkRange) then
                    seen[i]=true;queue[#queue+1]={i,entry[2]+1}
                end
            end
        end
    end
    return false
end
